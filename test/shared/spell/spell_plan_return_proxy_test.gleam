//// Which cycle of Proxies the plan loads (`genesis_prime/shared/spell/spell_plan`): only a
//// pair of Proxies on each struck unit whose rows prove the chain ends. Expected values come
//// from these places.
//// - Engineer's Electrocute tier 9, Spell4 55653: Spell4Effects 178592 starts 80426, whose
////   212971 starts 70410 on each struck unit; 212966 of 70410 starts 80424 there and 212967 of
////   80424 starts 70410 back, each after 1 ms and only while the caster holds fewer than 5
////   casts of 80425 (Prerequisite 37947, type 60, comparison 5 `Less`); 212969 and 212970 add
////   one 80425 at every go, which stacks to 5 (Spell4StackGroup 1504) and lasts 501 ms
////   (212968). `table_rows -- Spell4 55653 80426 70410 80424 80425`.
//// - Spell4 43568, 39246 and 45057 are cycles the rows prove no end of.

import genesis_prime/data/table/loader/store
import genesis_prime/shared/spell/spell_plan
import support/fixture_tables
import support/planted_table
import support/spell_tables
import tools/owned_test

/// Electrocute tier 9.
const electrocute = 55_653

/// The spells from Electrocute to the one that repeats.
const electrocute_chain = [55_653, 80_426, 70_410, 80_424, 70_410]

pub fn a_return_proxy_proven_to_end_plans_and_every_other_cycle_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let assert Ok(_) =
    spell_tables.ability_planned_alone(tables:, spell4_id: electrocute)
    as "Electrocute's chain ends by its own rows, so it plans"
  // 43568's chain comes back to 83558 by a Proxy with no gate.
  assert spell_tables.ability_planned_alone(tables:, spell4_id: 43_568)
    == Error(
      spell_plan.ProxyCycle(chain: [
        43_568, 83_072, 83_557, 83_558, 83_556, 83_558,
      ]),
    )
    as "an edge back with no gate proves no end"
  // Synthetic: no client row opens a threshold that loops, so Spell4 39254 is given the
  // thresholdTime of 39246 (`spell_plan_follow_up_threshold_test`).
  fixture_tables.changed(
    table: "Spell4",
    id: 39_254,
    with: [#("thresholdTime", cell(5000))],
    body: fn(tables) {
      assert spell_tables.ability_planned_alone(tables:, spell4_id: 39_246)
        == Error(spell_plan.ProxyCycle(chain: [39_246, 39_252, 39_254, 39_252]))
        as "a cycle of three spells through a stage stays refused"
    },
  )
  // Synthetic: no client row holds a Proc that leads back, so a copy of 45057's Proc row
  // 147119 gives its child 60724 a Proc that casts 45057.
  let assert Ok(id) = fixture_tables.next_id(table: "Spell4Effects")
  let assert Ok(looped) =
    fixture_tables.add(
      rows: fixture_tables.rows(),
      table: "Spell4Effects",
      copy_of: 147_119,
      id:,
      with: [#("spellId", cell(60_724)), #("dataBits01", cell(45_057))],
    )
  // No derived value is built: the load of the plans refuses the whole tables for this
  // cycle, and the case reads the one plan itself.
  fixture_tables.on_rows_deriving(
    rows: looped,
    reaching: [],
    derivations: [],
    body: fn(tables) {
      assert spell_tables.ability_planned_alone(tables:, spell4_id: 45_057)
        == Error(spell_plan.ProxyCycle(chain: [45_057, 60_724, 45_057]))
        as "a cycle of Procs stays refused"
    },
  )
}

pub fn a_return_proxy_with_no_proof_of_an_end_is_a_cycle_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(_) =
    spell_tables.ability_planned_alone(
      tables: fixture_tables.shared(),
      spell4_id: electrocute,
    )
    as "the unedited rows plan"
  // Each edit is synthetic: it takes away one part of the proof that Electrocute's rows give.
  // With neither 212969 nor 212970, no go adds an 80425 and the gate is always true.
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "Spell4Effects",
      id: 212_969,
    )
  let assert Ok(rows) =
    fixture_tables.remove(rows:, table: "Spell4Effects", id: 212_970)
  fixture_tables.on_rows(rows:, reaching: [], body: stays_a_cycle(
    _,
    "no go adds an 80425",
  ))
  refused_with(
    table: "Spell4Effects",
    id: 212_967,
    column: "prerequisiteIdCasterApply",
    value: 0,
    because: "the edge back has no gate",
  )
  refused_with(
    table: "Prerequisite",
    id: 37_947,
    column: "prerequisiteComparisonId0",
    value: 6,
    because: "the gate is \"at most\", not \"fewer than\"",
  )
  refused_with(
    table: "Spell4Effects",
    id: 212_967,
    column: "delayTime",
    value: 0,
    because: "a lap with no delay runs inside one rule call",
  )
  refused_with(
    table: "Spell4StackGroup",
    id: 1504,
    column: "stackCap",
    value: 4,
    because: "80425 stacks below the gate's 5, so the count never reaches it",
  )
  refused_with(
    table: "Spell4Effects",
    id: 212_968,
    column: "durationTime",
    value: 10,
    because: "80425 lasts no longer than 5 laps of 2 ms",
  )
}

pub fn a_return_proxy_needs_a_proxy_both_ways_on_each_struck_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(_) =
    spell_tables.ability_planned_alone(
      tables: fixture_tables.shared(),
      spell4_id: electrocute,
    )
    as "the unedited rows plan"
  // Each edit is synthetic. 212966, the edge from 70410 to 80424, made a Proc (kind 12,
  // lands a hit) that casts 80424, with the delayed gated Proxy back left as it is.
  fixture_tables.changes(
    edits: [
      #("Spell4Effects", 212_966, [
        #("effectType", cell(14)),
        #("targetFlags", cell(1)),
        #("delayTime", cell(0)),
        #("durationTime", cell(10_000)),
        #("dataBits00", cell(12)),
        #("dataBits01", cell(80_424)),
        #("dataBits02", cell(1_065_353_216)),
        #("dataBits03", cell(1)),
        #("dataBits04", cell(500)),
        #("dataBits05", cell(1)),
        #("prerequisiteIdCasterApply", cell(0)),
      ]),
    ],
    body: stays_a_cycle(_, "a Proc edge"),
  )
  refused_with(
    table: "Spell4Effects",
    id: 212_971,
    column: "targetFlags",
    value: 1,
    because: "70410 is entered by a Proxy on the caster",
  )
  // A copy of the gain row 228362 puts a gain of vital 5 on 70410 in phase 0, which the
  // entering Proxy would lift out of 70410.
  let assert Ok(id) = fixture_tables.next_id(table: "Spell4Effects")
  fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 228_362,
    id:,
    with: [
      #("spellId", cell(70_410)),
      #("dataBits00", cell(5)),
      #("phaseFlags", cell(1)),
    ],
    body: stays_a_cycle(_, "70410 holds a phase-0 gain"),
  )
}

fn cell(value: Int) -> planted_table.Cell {
  planted_table.Integer(value)
}

fn stays_a_cycle(tables: store.Tables, because: String) -> Nil {
  assert spell_tables.ability_planned_alone(tables:, spell4_id: electrocute)
    == Error(spell_plan.ProxyCycle(chain: electrocute_chain))
    as because
}

fn refused_with(
  table table: String,
  id id: Int,
  column column: String,
  value value: Int,
  because because: String,
) -> Nil {
  fixture_tables.changed(
    table:,
    id:,
    with: [#(column, cell(value))],
    body: stays_a_cycle(_, because),
  )
}
