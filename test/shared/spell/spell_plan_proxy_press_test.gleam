//// How the plan loads a RapidTap or ChargeRelease ability whose thresholdTime is 0
//// (`genesis_prime/shared/spell/spell_plan`). Expected values come from these places.
//// - ResolveProxyByCasterApply `0x1403d3520`: the press walks the ability's effects in
////   row order, skips every row that is not a Proxy or whose caster apply prerequisite is
////   0 (`0x1403d35c3`), and takes the dataBits00 spell of the first whose caster apply
////   passes; with none, ResolveThresholdSpell `0x1403bfd60` returns the press's own spell,
////   which the 285 test refuses (facts `cast.proxy_press`).
//// - FindSpell `0x1403acd90`: the Proxy's spell is looked up by its Spell4 id in the
////   registry built from the tables, and fails only for a Spell4 id with no row.
//// - The client's rows, kept in the fixture (`table_rows -- Spell4Effects 96985 96992
////   96993 56164`, `-- Spell4 42603 1421 30646`):
////   - Spell4 42603: castMethod 6 (RapidTap) on Spell4Base 26793, thresholdTime 0, the
////     Proxy rows 96985 (orderIndex 0, dataBits00 42604, caster apply 16450), 96992
////     (orderIndex 1, 42605, 16451) and 96993 (orderIndex 2, 42606, 16452), each gate a
////     type 59 condition on Spell4 42607.
////   - Spell4 1421: castMethod 6, thresholdTime 0, no Proxy row.
////   - Spell4 30646: castMethod 7 (ChargeRelease), thresholdTime 0, one Proxy row, 56164,
////     whose caster apply is 0.
//// - A Proxy whose dataBits08 is 1 names an ability, not a spell: its dataBits00 is a Spell4Base
////   id (the 11 rows, all in the six class attacks and the spell that starts one; the gate of a
////   branch holds the same number as its "held" object, and the ability book is keyed by
////   base, `GetSpellIdForTier` `0x1407a1440`). Its child is the tier 1 Spell4 row of that
////   base: Spell4 39157 is Whiplash (base 23500) and Spell4 61053 is Menacing Strike (base
////   39339), where Spell4 23500 is a Yeti test spell of base 10123 and Spell4 39339 is a
////   deprecated Spellslinger spell of base 23673 (`table_rows -- Spell4 23500 39339 39157
////   61053`). The client never resolves these Proxies, so the reading is of the data.
//// - `prerequisite.press_unread_types`: a press gate whose check draws a roll (type 37)
////   or reads the unit the press names second (types 50, 60, 108 and 130) is refused at load,
////   as an undecoded gate is (`Prerequisite.prerequisiteTypeId`).

import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/spell_plan.{type PlanError}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/spell_tables
import tools/coverage/proxy_child
import tools/owned_test
import unitest

pub fn threshold_spell_with_no_threshold_time_loads_as_a_proxy_press_only_when_a_proxy_is_gated_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let assert Ok(press) =
    spell_tables.ability_planned_alone(tables:, spell4_id: 42_603)
    as "42603 plans as an ability: its Proxies are gated on the caster"
  assert list.map(press.press_proxies, fn(proxy) {
      #(proxy.effect_id, proxy.spell.spell4_id)
    })
    == [
      #(Spell4EffectsId(96_985), Spell4Id(42_604)),
      #(Spell4EffectsId(96_992), Spell4Id(42_605)),
      #(Spell4EffectsId(96_993), Spell4Id(42_606)),
    ]
    as "the press holds the three gated Proxies of Spell4Effects 96985, 96992 and 96993 in row order (orderIndex 0, 1 and 2), each with the spell its dataBits00 names (0x1403d3520)"
  let assert Error(rapid_tap) =
    spell_tables.ability_planned_alone(tables:, spell4_id: 1421)
    as "1421 holds no Proxy"
  assert rapid_tap == spell_plan.NoThresholdTime(spell4_id: 1421)
    as "a RapidTap spell with thresholdTime 0 and no Proxy is refused as before (0x1403bfd60)"
  let assert Error(charge_release) =
    spell_tables.ability_planned_alone(tables:, spell4_id: 30_646)
    as "30646 holds only a Proxy with no caster apply"
  assert charge_release == spell_plan.NoThresholdTime(spell4_id: 30_646)
    as "a ChargeRelease spell whose only Proxy has caster apply 0 is refused as before: the press skips that row (0x1403d35c3)"
}

pub fn proxy_press_whose_proxy_spell_cannot_be_planned_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let missing = 400_000
  // Kept edit: Spell4Effects 96992, the Proxy of 42603 gated by 16451, made to name a
  // Spell4 id that has no row.
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 96_992,
    with: [#("dataBits00", planted_table.Integer(missing))],
    body: fn(tables) {
      assert spell_tables.ability_planned_alone(tables:, spell4_id: 42_603)
        == Error(spell_plan.NoRow(table: "Spell4", id: missing))
        as "FindSpell 0x1403acd90 fails for a Spell4 id with no row, and the client then casts no Proxy; the load refuses the row so that path cannot be reached at run time"
    },
  )
}

pub fn proxy_press_gate_holding_a_condition_type_the_server_does_not_read_is_refused_at_load_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 16451, the caster apply gate of Proxy row 96992, made a
  // condition of type 102, the type of Prerequisite 11196 and 11197 (Spell4Effects 69198
  // and 69199), which `Prerequisite.prerequisiteTypeId0` names and no decoder reads.
  fixture_tables.changed(
    table: "Prerequisite",
    id: 16_451,
    with: [#("prerequisiteTypeId0", planted_table.Integer(102))],
    body: fn(tables) {
      assert spell_tables.ability_planned_alone(tables:, spell4_id: 42_603)
        == Error(spell_plan.ApplyPrerequisiteNotRead(
          spell4_id: 42_603,
          effect_id: 96_992,
          prerequisite_type: 102,
        ))
        as "a gate holding a type no decoder reads is refused at load, as every apply gate is, not skipped at run time"
    },
  )
}

pub fn proxy_press_gate_that_needs_a_roll_or_the_second_unit_is_refused_at_load_test() -> Nil {
  use <- owned_test.run(60_000)
  [37, 60, 130]
  |> list.each(fn(type_id) {
    // Kept edit: Prerequisite 16451, the caster apply gate of Proxy row 96992, made a
    // condition of type 37 (a roll), of type 60 (the second unit's stacks) and then of type 130
    // (the second unit's groups).
    fixture_tables.changed(
      table: "Prerequisite",
      id: 16_451,
      with: [#("prerequisiteTypeId0", planted_table.Integer(type_id))],
      body: fn(tables) {
        let result =
          spell_tables.ability_planned_alone(tables:, spell4_id: 42_603)
        assert result
          == Error(spell_plan.ApplyPrerequisiteNotRead(
            spell4_id: 42_603,
            effect_id: 96_992,
            prerequisite_type: type_id,
          ))
          as "the refusal an undecoded gate gets, naming the spell, the Proxy row and the type"
        let assert Error(error) = result
        let text = spell_plan.describe(error:)
        assert string.contains(text, int.to_string(type_id))
          && string.ends_with(text, "which is not decoded")
          as "the text names the type and says it is not decoded, with no issue"
      },
    )
  })
}

/// The Spell4 id the child of Proxy row 96992 of the press spell 42603 plans as, or the load's
/// error.
fn child_named(tables tables: store.Tables) -> Result(Int, PlanError) {
  use press <- result.try(spell_tables.ability_planned_alone(
    tables:,
    spell4_id: 42_603,
  ))
  let assert Ok(proxy) =
    list.find(press.press_proxies, fn(proxy) {
      proxy.effect_id == Spell4EffectsId(96_992)
    })
    as "42603 holds the Proxy row 96992"
  Ok(proxy.spell.spell4_id.value)
}

pub fn a_proxy_that_names_a_base_plans_the_spell4_row_of_that_base_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Spell4Effects 96992, the Proxy of 42603 gated by 16451, made to name the
  // ability of a Spell4Base (dataBits08 1), the rows of the Stalker's and the Warrior's
  // class attacks.
  [#(23_500, 39_157), #(39_339, 61_053)]
  |> list.each(fn(named) {
    let #(base, tier_1) = named
    fixture_tables.changed(
      table: "Spell4Effects",
      id: 96_992,
      with: [
        #("dataBits00", planted_table.Integer(base)),
        #("dataBits08", planted_table.Integer(1)),
      ],
      body: fn(tables) {
        assert child_named(tables:) == Ok(tier_1)
          as {
            "a Proxy with dataBits08 1 and dataBits00 "
            <> int.to_string(base)
            <> " plans the tier 1 Spell4 row of base "
            <> int.to_string(base)
            <> ", Spell4 "
            <> int.to_string(tier_1)
            <> ", not the Spell4 row numbered "
            <> int.to_string(base)
          }
      },
    )
  })
}

pub fn a_proxy_with_no_base_flag_still_names_a_spell4_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let row = fn(id) {
    let assert Ok(row) = spell4_effects.get(tables:, id: Spell4EffectsId(id))
      as "the fixture holds the Stalker's Proxy rows"
    row
  }
  assert spell_plan.proxy_names_a_base(effect: row(131_698))
    && !spell_plan.proxy_names_a_base(effect: row(131_699))
    as "Proxy 131698 (dataBits08 1) names the Spell4Base 23500 and Proxy 131699, the default, has dataBits08 0"
  // Kept edit: Spell4Effects 96992 made to name 39339 in dataBits00 with dataBits08 0.
  // 39339 is a Spell4 id (a deprecated Spellslinger spell of base 23673) and a Spell4Base id
  // (whose tier 1 row is Spell4 61053), so only the flag tells the readings apart.
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 96_992,
    with: [#("dataBits00", planted_table.Integer(39_339))],
    body: fn(tables) {
      let assert Ok(row) =
        spell4_effects.get(tables:, id: Spell4EffectsId(96_992))
      assert spell_plan.proxy_named(tables:, effect: row) == 39_339
        as "a Proxy with dataBits08 0 reads dataBits00 39339 as the Spell4 id, not as the base whose tier 1 row is 61053"
    },
  )
  // Kept edit: Spell4Effects 96992 made to name no Spell4 id in dataBits00 and Spell4 1421,
  // a row of the table, in dataBits01.
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 96_992,
    with: [
      #("dataBits00", planted_table.Integer(0)),
      #("dataBits01", planted_table.Integer(1421)),
    ],
    body: fn(tables) {
      let assert Ok(row) =
        spell4_effects.get(tables:, id: Spell4EffectsId(96_992))
      assert spell_plan.proxy_named(tables:, effect: row) == 1421
        as "a Proxy with dataBits08 0 and no dataBits00 names the Spell4 row dataBits01 holds, as before"
    },
  )
}

// Reads the client's own tables after the planted row, so the second part runs alone in the
// client-suite part of `./check` (tag `client_rows`).
pub fn a_proxy_number_with_no_spell4_row_is_refused_and_listed_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  let number = 400_000
  // Kept edit: Spell4Effects 96992 made to name a number no Spell4 row holds, with
  // dataBits08 0. The client's readers find no spell for it (`FindSpell` `0x1403acd90`); the
  // refusal is the server's choice.
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 96_992,
    with: [#("dataBits00", planted_table.Integer(number))],
    body: fn(tables) {
      assert child_named(tables:)
        == Error(spell_plan.NoRow(table: "Spell4", id: number))
        as "a Proxy with dataBits08 0 whose number has no Spell4 row refuses the plan with NoRow, and is not read as a Spell4Base id"
    },
  )
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = proxy_child.report(tables:)
  let refused =
    list.filter(spell4_effects.all(tables), fn(row) {
      row.effect_type == 26
      && row.data_bits08 == 0
      && row.data_bits00 != 0
      && spell4.get(tables:, id: Spell4Id(row.data_bits00)) == Error(Nil)
    })
  assert refused != []
    as "the client's rows hold Proxy rows that name no Spell4 row"
  list.each(refused, fn(row) {
    assert string.contains(
      report,
      "Spell4Effects "
        <> int.to_string(row.id)
        <> " (number "
        <> int.to_string(row.data_bits00)
        <> ")",
    )
      as {
        "the coverage line lists Proxy "
        <> int.to_string(row.id)
        <> ", which names "
        <> int.to_string(row.data_bits00)
        <> ", a number with no Spell4 row"
      }
  })
}

pub fn a_proxy_base_without_tier_one_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let base = 400_000
  // Kept edit: Spell4Effects 96992 made to name, as a Spell4Base, a number no Spell4 row
  // holds as a base.
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 96_992,
    with: [
      #("dataBits00", planted_table.Integer(base)),
      #("dataBits08", planted_table.Integer(1)),
    ],
    body: fn(tables) {
      assert child_named(tables:)
        == Error(spell_plan.ProxyBaseHasNoTier1(
          spell4_id: 42_603,
          effect_id: 96_992,
          base:,
        ))
        as "a Proxy that names a base with no Spell4 row fails the load, naming the Proxy row and the base, and is not skipped"
    },
  )
  // Kept edit: Spell4 61053, the tier 1 row of base 39339, made tier 2, so the base holds
  // no tier 1 row.
  fixture_tables.changes(
    edits: [
      #("Spell4Effects", 96_992, [
        #("dataBits00", planted_table.Integer(39_339)),
        #("dataBits08", planted_table.Integer(1)),
      ]),
      #("Spell4", 61_053, [#("tierIndex", planted_table.Integer(2))]),
    ],
    body: fn(tables) {
      let assert Error(error) = child_named(tables:)
      assert error
        == spell_plan.ProxyBaseHasNoTier1(
          spell4_id: 42_603,
          effect_id: 96_992,
          base: 39_339,
        )
        as "a base whose only rows are above tier 1 fails the same way"
      let text = spell_plan.describe(error:)
      assert string.contains(text, "96992") && string.contains(text, "39339")
        as "the text names the Proxy row and the base"
    },
  )
}

pub fn a_proxy_base_with_several_tier_one_rows_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let base = 400_000
  // Kept edit: Spell4Effects 96992 made to name, as a Spell4Base, a number no Spell4 row
  // holds as a base (outside the ability book, whose tiers the table load already refuses to
  // repeat: `spell_tier`), and Spell4 2656 and 1421 made two tier 1 rows of it.
  fixture_tables.changes(
    edits: [
      #("Spell4Effects", 96_992, [
        #("dataBits00", planted_table.Integer(base)),
        #("dataBits08", planted_table.Integer(1)),
      ]),
      #("Spell4", 2656, [
        #("spell4BaseIdBaseSpell", planted_table.Integer(base)),
        #("tierIndex", planted_table.Integer(1)),
      ]),
      #("Spell4", 1421, [
        #("spell4BaseIdBaseSpell", planted_table.Integer(base)),
        #("tierIndex", planted_table.Integer(1)),
      ]),
    ],
    body: fn(tables) {
      let assert Error(error) = child_named(tables:)
        as "a base with two tier 1 rows does not plan: no row is chosen silently"
      assert error
        == spell_plan.ProxyBaseHasSeveralTier1(
          spell4_id: 42_603,
          effect_id: 96_992,
          base:,
          rows: [1421, 2656],
        )
        as "the error names the Proxy row, the base and both tier 1 rows, in id order"
      let text = spell_plan.describe(error:)
      assert string.contains(text, "96992")
        && string.contains(text, "400000")
        && string.contains(text, "1421")
        && string.contains(text, "2656")
        as "the text names the Proxy row, the base and both rows"
    },
  )
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn every_press_spell_of_the_client_plans_but_the_two_the_plan_cannot_read_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let #(planned, refused) =
    spell_plan.press_spell_ids(tables:, sources:)
    |> list.map(fn(spell4_id) {
      spell_tables.ability_planned_alone(tables:, spell4_id:)
      |> result.map_error(fn(error) { #(spell4_id, error) })
    })
    |> result.partition
  assert list.length(planned) == 38
    as "38 of the client's press spells (a RapidTap or ChargeRelease spell with thresholdTime 0 and a gated Proxy row) plan as an ability"
  assert list.sort(refused, fn(a, b) { int.compare(a.0, b.0) })
    == [
      #(
        34_759,
        spell_plan.ApplyPrerequisiteNotRead(
          spell4_id: 34_759,
          effect_id: 69_198,
          prerequisite_type: 102,
        ),
      ),
      #(76_511, spell_plan.NoRow(table: "Spell4Base", id: 76_506)),
    ]
    as "Spell4 34759 is refused for the type 102 gate (Prerequisite 11196) of its Proxy row 69198, which no decoder reads; were it read, its child 34760 is refused for row 69200, aimed by flag 5. Spell4 76511 is refused for the Spell4Base row 76506 its tree names, which the client's table does not hold"
}
