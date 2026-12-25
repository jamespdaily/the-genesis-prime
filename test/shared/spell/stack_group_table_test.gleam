//// The stack-group rule (`genesis_prime/shared/spell/lasting.stack_verdict`) on every row of the
//// client's Spell4StackGroup table, read from the fixture's whole table: each group, whatever
//// its cap and type, gives a verdict, and the verdict follows the group's type and cap
//// (`Spell4StackGroup.stackCap`, `Spell4StackGroup.stackTypeEnum`,
//// `Spell4StackGroup.server_rule`).

import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/spell4_stack_group
import genesis_prime/shared/spell/lasting.{
  type CasterCast, CasterCast, Lands, Refreshes, Refused, StackedCast,
}
import gleam/int
import gleam/list
import support/fixture_tables
import tools/owned_test

fn casts_of(
  caster caster: Int,
  stack stack: lasting.Stack,
  spell spell: Int,
  count count: Int,
) -> List(CasterCast) {
  list.repeat(Nil, count)
  |> list.index_map(fn(_, index) {
    CasterCast(
      caster:,
      cast: StackedCast(
        cast_id: caster * 100_000 + index,
        spell4_id: Spell4Id(spell),
        stack:,
        started_ms: { index + 1 } * 100,
      ),
    )
  })
}

pub fn every_real_group_gets_a_verdict_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = spell4_stack_group.all(fixture_tables.shared())
  assert rows != [] as "the fixture holds the client's Spell4StackGroup table"
  list.each(rows, fn(row) {
    let group = "group " <> int.to_string(row.id)
    let stack =
      lasting.stack_of_group(
        group_id: row.id,
        cap: row.stack_cap,
        type_enum: row.stack_type_enum,
        priority: 100,
      )
    assert row.stack_type_enum >= 0 && row.stack_type_enum <= 6
      as { group <> " has a type from 0 to 6, the range the rule reads" }
    let spell = 1_000_000 + row.id
    case row.stack_cap >= 1 {
      True -> {
        // The caster's own casts fill the cap: its next cast takes the oldest off.
        let own = casts_of(caster: 1, stack:, spell:, count: row.stack_cap)
        assert lasting.stack_verdict(
            casts: own,
            caster: 1,
            spell4_id: Spell4Id(spell),
            stack:,
          )
          == Refreshes(pushed_off: list.take(own, 1))
          as {
            group <> ": a cast at its caster's own cap takes the oldest off"
          }
        // A second caster's casts fill it: type 0 counts them against a third caster's cast,
        // every other type counts only the caster's own.
        let others = casts_of(caster: 2, stack:, spell:, count: row.stack_cap)
        assert lasting.stack_verdict(
            casts: others,
            caster: 1,
            spell4_id: Spell4Id(spell),
            stack:,
          )
          == case stack.kind {
            lasting.SharedByCasters ->
              Refreshes(pushed_off: list.take(others, 1))
            _ -> Lands
          }
          as {
            group
            <> ": another caster's casts at the cap count only in a type 0 group"
          }
        assert lasting.stack_verdict(
            casts: list.take(own, row.stack_cap - 1),
            caster: 1,
            spell4_id: Spell4Id(spell),
            stack:,
          )
          == Lands
          as { group <> ": a cast under the cap pushes nothing off" }
      }
      False -> {
        // A cap of 0 keeps one cast per spell and caster.
        let held = casts_of(caster: 1, stack:, spell:, count: 1)
        assert lasting.stack_verdict(
            casts: held,
            caster: 1,
            spell4_id: Spell4Id(spell),
            stack:,
          )
          == Refreshes(pushed_off: held)
          as { group <> ": a recast of the same spell replaces it" }
        assert lasting.stack_verdict(
            casts: held,
            caster: 1,
            spell4_id: Spell4Id(spell + 1),
            stack:,
          )
          == Lands
          as { group <> ": another spell of the group lands" }
        assert lasting.stack_verdict(
            casts: held,
            caster: 2,
            spell4_id: Spell4Id(spell),
            stack:,
          )
          == Lands
          as { group <> ": another caster's cast of the spell lands" }
      }
    }
    // A holder of higher priority refuses the group's cast wherever it counts: the caster's
    // own holder with 149 and, in a type 0 group at a cap, another caster's holder with 148;
    // a group that counts only each caster's own casts lands another caster's.
    let strong =
      lasting.stack_of_group(
        group_id: row.id,
        cap: row.stack_cap,
        type_enum: row.stack_type_enum,
        priority: 200,
      )
    let held = casts_of(caster: 1, stack: strong, spell:, count: 1)
    assert lasting.stack_verdict(
        casts: held,
        caster: 1,
        spell4_id: Spell4Id(spell),
        stack:,
      )
      == Refused(result: cast_result.StackingCasterHasMorePowerfulSpells)
      as { group <> ": a stronger cast of the caster's own refuses with 149" }
    assert lasting.stack_verdict(
        casts: held,
        caster: 2,
        spell4_id: Spell4Id(spell),
        stack:,
      )
      == case stack.kind, row.stack_cap >= 1 {
        lasting.SharedByCasters, True ->
          Refused(result: cast_result.StackingTargetHasMorePowerfulSpells)
        _, _ -> Lands
      }
      as {
        group
        <> ": another caster's stronger cast refuses only in a capped type 0 group, with 148"
      }
  })
}
