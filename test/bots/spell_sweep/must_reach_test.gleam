//// What a swept spell must reach (`bots/spell_sweep/must_reach`), read from the client's rows:
//// whom each row aims at, which rows call for nobody and why, and that every swept spell has
//// an answer.

import bots/spell_sweep/answer.{Ally, Foe, Self, Summon}
import bots/spell_sweep/gate
import bots/spell_sweep/must_reach.{
  NoRows, Nobody, OnlyGated, OnlyMarks, OnlyResource, OnlyStages, Parts,
}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import gleam/dict
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/fixture_tables
import support/planted_table
import tools/owned_test
import unitest

const baseline_file = "test/fixture/spell_sweep/baseline.tsv"

fn called(
  tables: table_store.Tables,
  spell4_id: Int,
) -> Result(must_reach.CalledFor, must_reach.Failure) {
  must_reach.of_spell(source: must_reach.source(tables:), spell4_id:)
}

/// Each row's aim, followed through the spells the Proxies start.
pub fn a_spell_calls_for_the_units_its_rows_and_its_childrens_rows_aim_at_test() -> Nil {
  use <- owned_test.run(60_000)
  let source = must_reach.source(tables: fixture_tables.shared())
  list.each(
    [
      #("Kick strikes its area", 58_591, [Foe]),
      #("Leap moves its caster, and a child of its child strikes", 32_128, [
        Foe,
        Self,
      ]),
      #("Mending Probes' child heals the caster and the area", 41_333, [
        Ally,
        Self,
      ]),
      #("Steadfast acts on its caster", 48_117, [Self]),
      #("Artillerybot makes a pet for each faction", 42_814, [Summon]),
      #("Psychic Frenzy 5 damages the area", 55_377, [Foe, Self]),
      #("Geist makes a pet and buffs its caster", 36_155, [Self, Summon]),
      #("Ricochet 9 strikes and buffs its caster", 54_836, [Foe, Self]),
      #("Personal Defense Unit 1 acts on its caster", 44_471, [Self]),
    ],
    fn(row) {
      let #(what, spell4_id, parts) = row
      let found = must_reach.of_spell(source:, spell4_id:)
      assert found == Ok(Parts(parts:))
        as { what <> ": " <> string.inspect(found) }
    },
  )
}

const mark_type = 17

const resource_type = 1

const proxy_type = 26

/// A gate of a Prerequisite row that is not a faction: Leap's row 129471 holds it.
const other_gate = 24_581

fn cell(column: String, value: Int) -> #(String, planted_table.Cell) {
  #(column, planted_table.Integer(value))
}

/// Rows that mark, wait or give a resource call for nobody, and the walk ends where spells
/// start each other. An edited row gives a case no client row holds alone.
pub fn a_row_that_only_marks_waits_for_a_gate_or_gives_a_resource_calls_for_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kick holds a knockdown (140382) and a damage row (140383): the knockdown is made a mark,
  // so the damage row is the one row left.
  let kick = fn(damage) {
    [
      #("Spell4Effects", 140_382, [cell("effectType", mark_type)]),
      #("Spell4Effects", 140_383, damage),
    ]
  }
  // Psychic Frenzy 5's damage row (132109) is made a mark and its Proxy (132110) names no
  // spell, so what is left of it is in its stages.
  let frenzy = [
    #("Spell4Effects", 132_109, [cell("effectType", mark_type)]),
    #("Spell4Effects", 132_110, [cell("dataBits00", 0), cell("dataBits01", 0)]),
  ]
  list.each(
    [
      #("Artillerybot's Limiter is a mark", [], 56_487, Nobody(why: OnlyMarks)),
      #(
        "Geist's row 178041 marks the area and calls for no foe",
        [],
        36_155,
        Parts(parts: [Self, Summon]),
      ),
      #("Leap's gated row 129471", [], 54_606, Nobody(why: OnlyGated)),
      #(
        "a row that gives a resource",
        kick([cell("effectType", resource_type)]),
        58_591,
        Nobody(why: OnlyResource),
      ),
      #(
        "a row of no phase",
        kick([cell("phaseFlags", 0)]),
        58_591,
        Nobody(why: OnlyGated),
      ),
      #(
        "a row behind a gate",
        kick([cell("prerequisiteIdCasterApply", other_gate)]),
        58_591,
        Nobody(why: OnlyGated),
      ),
      #(
        "a Proxy behind its dataBits06 gate",
        [#("Spell4Effects", 98_350, [cell("dataBits06", other_gate)])],
        32_128,
        Nobody(why: OnlyGated),
      ),
      // Leap 32128 starts 43051, which starts 43046, whose Proxy 201959 is made to start
      // Leap again.
      #(
        "spells that start each other",
        [#("Spell4Effects", 201_959, [cell("dataBits00", 32_128)])],
        32_128,
        Parts(parts: [Foe, Self]),
      ),
      #(
        "a Proxy that names no spell",
        [
          #("Spell4Effects", 98_350, [
            cell("effectType", proxy_type),
            cell("dataBits00", 0),
            cell("dataBits01", 0),
          ]),
        ],
        32_128,
        Nobody(why: NoRows),
      ),
      #("a spell left with its stages", frenzy, 55_377, Nobody(why: OnlyStages)),
    ],
    fn(row) {
      let #(what, edits, spell4_id, expected) = row
      use tables <- fixture_tables.changes_deriving(edits:, derivations: [])
      let found = called(tables, spell4_id)
      assert found == Ok(expected) as { what <> ": " <> string.inspect(found) }
    },
  )
}

/// Every spell the sweep presses, at each tier, calls for a unit or says why it calls for
/// none, and no row the walk needs is missing or aims at something unknown. Such a row is named.
pub fn every_swept_spell_calls_for_a_unit_or_names_why_it_calls_for_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let absent = 999_999
  let assert Ok(kick) =
    spell4.get(tables: fixture_tables.shared(), id: Spell4Id(58_591))
    as "the fixture holds Kick"
  {
    use tables <- fixture_tables.changes_deriving(
      edits: [
        #("Spell4Base", kick.spell4_base_id_base_spell, [
          cell("spell4TargetMechanicId", absent),
        ]),
      ],
      derivations: [],
    )
    let assert Error(failure) = called(tables, 58_591)
      as "a missing row stops the reading"
    assert failure
      == must_reach.NoMechanics(
        spell4_id: 58_591,
        missing: target_mechanic.NoTargetMechanicsRow(id: absent),
      )
      as string.inspect(failure)
    assert string.contains(
      must_reach.describe(failure:),
      "Spell4TargetMechanics 999999",
    )
      as "the message names the table and the row"
  }
  {
    use tables <- fixture_tables.changes_deriving(
      edits: [#("Spell4Effects", 140_383, [cell("targetFlags", 8)])],
      derivations: [],
    )
    let found = called(tables, 58_591)
    assert found
      == Error(must_reach.UnreadAim(effect_id: 140_383, target_flags: 8))
      as {
        "a row whose aim is not known stops the reading: "
        <> string.inspect(found)
      }
  }
  assert called(fixture_tables.shared(), absent)
    == Error(must_reach.NoSpellRow(spell4_id: absent))
    as "a spell with no Spell4 row is named"
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(lines) = gate.parse(text:) as "the baseline file parses"
  let tables = client_tables.shared()
  let ids = list.map(lines, fn(line) { line.spell4_id })
  let found = case must_reach.of_spells(tables:, spell4_ids: ids) {
    Ok(found) -> found
    Error(failure) -> panic as must_reach.describe(failure:)
  }
  let effects = spell_plan.effects_by_spell(tables:)
  list.each(ids, fn(id) {
    case dict.get(found, id) {
      Ok(Parts(parts: [_, ..])) -> Nil
      Ok(Nobody(why: NoRows)) -> {
        assert dict.get(effects, id) == Error(Nil)
          as {
            "a spell with effect rows says why they call for nobody: "
            <> int.to_string(id)
          }
      }
      Ok(Nobody(..)) -> Nil
      Ok(Parts(parts: [])) | Error(Nil) ->
        panic as { "no answer for " <> int.to_string(id) }
    }
  })
}
