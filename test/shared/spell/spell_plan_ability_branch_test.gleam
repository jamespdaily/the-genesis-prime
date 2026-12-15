//// The class attacks whose Proxy rows are chosen by the abilities the player holds, and the
//// Proxy rows that name an ability by its Spell4Base (`spell_plan.proxy_names_a_base`).
//// Expected values come from these places.
//// - The client's rows (`table_rows -- Spell4Effects 131697 131698 131699 132546 132547
////   132548`, `-- Prerequisite 23039 23040 23041 23082 23083 23084`, `-- Spell4 55198 55543`):
////   - Spell4 55198 (Stalker - Class Right Click Attack) holds Proxy 131697 (dataBits00
////     23148, dataBits08 1, gate 23039: a type 221 condition on object 23148, comparison 1),
////     131698 (23500, 1, gate 23041: 23148 comparison 2 and 23500 comparison 1) and 131699
////     (2656, 0, gate 23040: 23148 comparison 2 and 23505 comparison 2). The Spell4Base 23148 is
////     Shred (Spell4 38765 is its tier 1 row; there is no Spell4 row 23148) and 23500 is
////     Whiplash (39157).
////   - Spell4 55543 (Warrior - Class Auto Attack 1) holds 132546 (398, 0, gate 23082: neither
////     18309 nor 39339 held), 132547 (18309, 1, gate 23083) and 132548 (39339, 1, gate 23084).
////     The bases are Relentless Strikes (Spell4 32078) and Menacing Strike (61053); Spell4
////     39339 is a deprecated Spellslinger spell whose Spell4Effects row 85996 changes vital 9.
////   - Type 221 is a test of the player's active action set for the ability: comparison 1 is
////     held and 2 is not held (`0x1404a2100` case 0xdd); the word it compares
////     is read as a Spell4Base id, which fits all 15 gated rows (a reading of the data,
////     fairly sure).
//// - The Spell4 table: a base's tier 1 row is its row with tierIndex 1 (`GetSpellIdForTier`
////   `0x1407a1440`).

import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/spell_plan.{type Spell}
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/client_tables
import support/fact_file
import support/fixture_tables
import support/spell_tables
import tools/coverage/fact_record
import tools/coverage/proxy_child
import tools/owned_test
import unitest

/// The Proxy children of a planned spell: the Proxy row and the Spell4 id it plans, by row.
fn proxy_children(spell spell: Spell) -> List(#(Int, Int)) {
  list.filter_map(spell.effects, fn(planned) {
    case planned.kind {
      spell_plan.ProxyEffect(proxy:) ->
        Ok(#(proxy.effect_id.value, proxy.spell.spell4_id.value))
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

pub fn the_stalkers_attack_plans_with_its_three_proxies_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(attack) =
    spell_tables.ability_planned_alone(
      tables: fixture_tables.shared(),
      spell4_id: 55_198,
    )
    as "Spell4 55198 plans: its Proxy 131697 names the Spell4Base 23148, whose tier 1 row is 38765"
  assert proxy_children(spell: attack)
    == [#(131_697, 38_765), #(131_698, 39_157), #(131_699, 2656)]
    as "the tree holds Shred 38765 (Proxy 131697), Whiplash 39157 (131698) and the default Claw Slash 2656 (131699)"
}

pub fn the_warriors_attack_plans_with_its_three_proxies_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(attack) =
    spell_tables.ability_planned_alone(
      tables: fixture_tables.shared(),
      spell4_id: 55_543,
    )
    as "Spell4 55543 plans: the vital 9 row 85996 belongs to Spell4 39339, a Spellslinger spell its plan no longer reaches"
  assert proxy_children(spell: attack)
    == [#(132_546, 398), #(132_547, 32_078), #(132_548, 61_053)]
    as "the tree holds the default 398 (Proxy 132546), Relentless Strikes 32078 (132547) and Menacing Strike 61053 (132548)"
}

/// What the type 221 conditions of a gate say: the objects held and the objects not held.
type Gate {
  Gate(held: List(Int), not_held: List(Int))
}

/// The type 221 conditions of a Proxy row's caster apply prerequisite, or Error when it has
/// none.
fn gate_of(
  tables tables: store.Tables,
  row row: spell4_effects.Spell4Effects,
) -> Result(Gate, Nil) {
  use gate <- result.try(prerequisite.get(
    tables:,
    id: id.PrerequisiteId(row.prerequisite_id_caster_apply),
  ))
  let conditions =
    [
      #(
        gate.prerequisite_type_id0,
        gate.prerequisite_comparison_id0,
        gate.object_id0,
      ),
      #(
        gate.prerequisite_type_id1,
        gate.prerequisite_comparison_id1,
        gate.object_id1,
      ),
      #(
        gate.prerequisite_type_id2,
        gate.prerequisite_comparison_id2,
        gate.object_id2,
      ),
    ]
    |> list.filter(fn(condition) { condition.0 == 221 })
  case conditions {
    [] -> Error(Nil)
    _ ->
      Ok(Gate(
        held: list.filter_map(conditions, fn(condition) {
          case condition.1 {
            1 -> Ok(condition.2)
            _ -> Error(Nil)
          }
        }),
        not_held: list.filter_map(conditions, fn(condition) {
          case condition.1 {
            2 -> Ok(condition.2)
            _ -> Error(Nil)
          }
        }),
      ))
  }
}

fn proxies_of(
  tables tables: store.Tables,
) -> List(spell4_effects.Spell4Effects) {
  list.filter(spell4_effects.all(tables), fn(row) { row.effect_type == 26 })
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn every_type_221_proxy_is_a_default_or_an_ability_branch_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let gated =
    list.filter_map(proxies_of(tables:), fn(row) {
      gate_of(tables:, row:) |> result.map(fn(gate) { #(row, gate) })
    })
  let is_default = fn(entry: #(spell4_effects.Spell4Effects, Gate)) {
    !spell_plan.proxy_names_a_base(effect: entry.0)
    && { entry.1 }.held == []
    && { entry.1 }.not_held != []
  }
  let is_branch = fn(entry: #(spell4_effects.Spell4Effects, Gate)) {
    spell_plan.proxy_names_a_base(effect: entry.0)
    && list.contains({ entry.1 }.held, { entry.0 }.data_bits00)
  }
  assert list.length(gated) == 15
    as "15 Proxy rows of the 16,929 are gated by a type 221 condition"
  assert list.all(gated, fn(entry) { is_default(entry) != is_branch(entry) })
    as "no gated row is both a default and a branch, and none is neither"
  assert list.length(list.filter(gated, is_default)) == 5
    as "5 are defaults: dataBits08 0 and every type 221 condition is not held (comparison 2)"
  assert list.length(list.filter(gated, is_branch)) == 10
    as "10 are ability branches: dataBits08 1 and a held condition (comparison 1) whose object is the row's dataBits00"
  let flagged =
    list.filter(proxies_of(tables:), fn(row) {
      spell_plan.proxy_names_a_base(effect: row)
    })
    |> list.map(fn(row) { row.id })
  assert list.length(proxies_of(tables:)) == 16_929
    as "the table holds 16,929 Proxy rows"
  assert flagged
    == [
      129_377, 129_383, 129_402, 129_403, 131_697, 131_698, 132_531, 132_547,
      132_548, 132_830, 228_322,
    ]
    as "dataBits08 is 1 on exactly 11 Proxy rows: the 10 branches and Spell4Effects 228322, which no type 221 gate holds"
}

/// Whether the number is the id of a Spell4 row whose own base is another number.
fn names_another_spell(
  tables tables: store.Tables,
  number number: Int,
) -> Bool {
  case spell4.get(tables:, id: id.Spell4Id(number)) {
    Ok(row) -> row.spell4_base_id_base_spell != number
    Error(Nil) -> False
  }
}

pub fn every_branch_resolves_to_the_tier_1_row_of_its_base_and_never_to_the_same_numbered_spell4_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let flagged =
    list.filter(proxies_of(tables:), fn(row) {
      spell_plan.proxy_names_a_base(effect: row)
    })
  assert list.length(flagged) == 11
    as "11 Proxy rows name a Spell4Base: the 10 branches and Spell4Effects 228322"
  let resolved =
    list.map(flagged, fn(row) {
      let named = spell_plan.proxy_named(tables:, effect: row)
      let assert Ok(child) = spell4.get(tables:, id: id.Spell4Id(named))
        as {
          "Proxy "
          <> int.to_string(row.id)
          <> " names a Spell4 row the table holds"
        }
      assert child.spell4_base_id_base_spell == row.data_bits00
        && child.tier_index == 1
        as {
          "Proxy "
          <> int.to_string(row.id)
          <> " resolves to the tier 1 row of Spell4Base "
          <> int.to_string(row.data_bits00)
          <> ", and Spell4 "
          <> int.to_string(named)
          <> " is not"
        }
      // Spell4 ids and Spell4Base ids share one number range: the same number as a Spell4
      // id is a spell of another base, which the old reading planned.
      case names_another_spell(tables:, number: row.data_bits00) {
        True -> {
          assert named != row.data_bits00
            as {
              "Proxy "
              <> int.to_string(row.id)
              <> " is not planned as the Spell4 row "
              <> int.to_string(row.data_bits00)
              <> " of another base"
            }
          Nil
        }
        False -> Nil
      }
      named
    })
  assert flagged
    |> list.filter(fn(row) {
      names_another_spell(tables:, number: row.data_bits00)
    })
    |> list.map(fn(row) { row.data_bits00 })
    |> list.unique
    |> list.sort(int.compare)
    == [18_309, 19_102, 21_613, 23_500, 25_623, 26_468, 27_638, 38_201, 39_339]
    as "10 of the 11 rows name a number that is also the id of a Spell4 row of another base, 9 different numbers (27638 twice); the 11th, 23148, is no Spell4 id"
  assert list.length(list.unique(resolved)) == 10
    as "the 11 rows name 10 different spells: Spell4Effects 132830 and 228322 name the same base 27638"
  let defaults =
    list.filter(proxies_of(tables:), fn(row) {
      case gate_of(tables:, row:) {
        Ok(gate) -> row.data_bits08 == 0 && gate.held == []
        Error(Nil) -> False
      }
    })
  assert list.length(defaults) == 5
    as "the 5 default Proxies are read as Spell4 ids as before"
  list.each(
    list.append(resolved, list.map(defaults, fn(row) { row.data_bits00 })),
    fn(spell4_id) {
      let planned = spell_tables.ability_planned_alone(tables:, spell4_id:)
      assert result.is_ok(planned)
        as {
          "Spell4 "
          <> int.to_string(spell4_id)
          <> " plans with no error: "
          <> string.inspect(result.map(planned, fn(_) { Nil }))
        }
    },
  )
}

/// Whether the number is the id of a Spell4Base row.
fn is_a_base(tables tables: store.Tables, number number: Int) -> Bool {
  result.is_ok(spell4_base.get(tables:, id: Spell4BaseId(number)))
}

/// Whether the number is the id of a Spell4 row (what `FindSpell` `0x1403acd90` finds).
fn is_a_spell4(tables tables: store.Tables, number number: Int) -> Bool {
  result.is_ok(spell4.get(tables:, id: id.Spell4Id(number)))
}

/// The classes a Proxy row's dataBits00 satisfies, read from the two tables with no help of
/// `spell_plan.proxy_class`.
fn classes_the_tables_give(
  tables tables: store.Tables,
  row row: spell4_effects.Spell4Effects,
) -> List(spell_plan.ProxyClass) {
  let number = row.data_bits00
  [
    #(spell_plan.ProxyNumberZero, number == 0),
    #(spell_plan.ProxyNamesSpell4, number != 0 && is_a_spell4(tables:, number:)),
    #(
      spell_plan.ProxyNamesBaseOnly,
      number != 0
        && !is_a_spell4(tables:, number:)
        && is_a_base(tables:, number:),
    ),
    #(
      spell_plan.ProxyNamesNeither,
      number != 0
        && !is_a_spell4(tables:, number:)
        && !is_a_base(tables:, number:),
    ),
  ]
  |> list.filter_map(fn(entry) {
    case entry.1 {
      True -> Ok(entry.0)
      False -> Error(Nil)
    }
  })
}

/// The Proxy rows of the table whose dataBits08 is `flag` and whose class is `class`.
fn rows_of_class(
  tables tables: store.Tables,
  class class: spell_plan.ProxyClass,
  flag flag: Int,
) -> List(spell4_effects.Spell4Effects) {
  list.filter(proxies_of(tables:), fn(row) {
    row.data_bits08 == flag
    && spell_plan.proxy_class(tables:, effect: row) == class
  })
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn every_proxy_row_falls_in_exactly_one_class_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = proxies_of(tables:)
  assert rows != [] as "the table holds Proxy rows"
  list.each(rows, fn(row) {
    assert classes_the_tables_give(tables:, row:)
      == [spell_plan.proxy_class(tables:, effect: row)]
      as {
        "Proxy "
        <> int.to_string(row.id)
        <> " (dataBits00 "
        <> int.to_string(row.data_bits00)
        <> ") is in the one class the tables give: 0 is no number, a Spell4 id, else a Spell4Base id, else neither"
      }
  })
  let grouped =
    list.group(rows, fn(row) { spell_plan.proxy_class(tables:, effect: row) })
  assert list.fold(dict.values(grouped), 0, fn(sum, group) {
      sum + list.length(group)
    })
    == list.length(rows)
    as "the classes' rows sum to the Proxy rows of the table"
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn a_proxy_row_with_flag_zero_plans_its_spell4_id_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = rows_of_class(tables:, class: spell_plan.ProxyNamesSpell4, flag: 0)
  assert rows != []
    as "the Proxy rows with dataBits08 0 that name a Spell4 row are found"
  let also_a_base =
    list.filter(rows, fn(row) {
      is_a_base(tables:, number: row.data_bits00)
      && names_another_spell(tables:, number: row.data_bits00)
    })
  assert also_a_base != []
    as "some of those rows name a number that is a Spell4Base id of another spell too: the rows the old reading doubted"
  list.each(rows, fn(row) {
    assert spell_plan.proxy_named(tables:, effect: row) == row.data_bits00
      as {
        "Proxy "
        <> int.to_string(row.id)
        <> " plans Spell4 "
        <> int.to_string(row.data_bits00)
        <> ", the id FindSpell finds in `0x1403d3520`, whatever Spell4Base the number is"
      }
  })
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn a_proxy_row_with_flag_one_plans_the_tier_one_of_its_base_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // A marked guess: no client code reads dataBits08 (`Spell4Effects.effectType.26.base`).
  let flagged =
    list.filter(proxies_of(tables:), fn(row) { row.data_bits08 == 1 })
  assert flagged != [] as "the Proxy rows with dataBits08 1 are found"
  assert list.all(flagged, fn(row) {
    spell_plan.proxy_class(tables:, effect: row) != spell_plan.ProxyNumberZero
  })
    as "every Proxy row with dataBits08 1 names a number in dataBits00, a Spell4Base id the client's readers would not find as a Spell4 id or one that is also another spell's"
  list.each(flagged, fn(row) {
    let named = spell_plan.proxy_named(tables:, effect: row)
    let assert Ok(child) = spell4.get(tables:, id: id.Spell4Id(named))
      as {
        "Proxy "
        <> int.to_string(row.id)
        <> " names a Spell4 row the table holds"
      }
    assert child.spell4_base_id_base_spell == row.data_bits00
      && child.tier_index == 1
      as {
        "Proxy "
        <> int.to_string(row.id)
        <> " plans the tier 1 row of Spell4Base "
        <> int.to_string(row.data_bits00)
        <> ", not Spell4 "
        <> int.to_string(named)
      }
  })
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn no_flag_zero_proxy_row_has_a_gate_naming_its_own_number_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let named =
    list.filter(proxies_of(tables:), fn(row) {
      row.data_bits08 == 0
      && spell_plan.proxy_class(tables:, effect: row)
      != spell_plan.ProxyNumberZero
    })
  assert named != []
    as "the Proxy rows with dataBits08 0 that name a number are found"
  list.each(named, fn(row) {
    case gate_of(tables:, row:) {
      Ok(gate) -> {
        assert !list.contains(
          list.append(gate.held, gate.not_held),
          row.data_bits00,
        )
          as {
            "Proxy "
            <> int.to_string(row.id)
            <> " with dataBits08 0 holds a type 221 gate that names its own number "
            <> int.to_string(row.data_bits00)
            <> ", as the gated rows with dataBits08 1 do"
          }
        Nil
      }
      Error(Nil) -> Nil
    }
  })
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn a_periodic_proxy_names_its_second_value_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // A marked guess: no client code reads dataBits01 of a Proxy
  // (`Spell4Effects.effectType.26.periodic`).
  let periodic =
    list.filter(proxies_of(tables:), fn(row) {
      spell_plan.proxy_class(tables:, effect: row) == spell_plan.ProxyNumberZero
    })
  assert periodic != [] && list.all(periodic, fn(row) { row.data_bits00 == 0 })
    as "the Proxy rows whose dataBits00 is zero are found and name no number there"
  let named =
    list.filter(periodic, fn(row) {
      is_a_spell4(tables:, number: row.data_bits01)
    })
  assert named != [] as "some of them hold a Spell4 row in dataBits01"
  list.each(periodic, fn(row) {
    let expected = case is_a_spell4(tables:, number: row.data_bits01) {
      True -> row.data_bits01
      False -> 0
    }
    assert spell_plan.proxy_named(tables:, effect: row) == expected
      as {
        "Proxy "
        <> int.to_string(row.id)
        <> " names its dataBits01 when the Spell4 table holds it, else nothing"
      }
  })
}

/// A count as the fact file writes it: groups of three digits apart by commas.
fn with_commas(number number: Int) -> String {
  int.to_string(number)
  |> string.to_graphemes
  |> list.reverse
  |> list.sized_chunk(3)
  |> list.map(fn(chunk) { chunk |> list.reverse |> string.concat })
  |> list.reverse
  |> string.join(",")
}

/// What the classification counts on the client's rows, by the label the coverage line and the
/// fact file's statement of `Spell4Effects.effectType.26` give each.
fn measured_counts(tables tables: store.Tables) -> List(#(String, Int)) {
  let rows = proxies_of(tables:)
  let in_class = fn(class) {
    list.count(rows, fn(row) {
      spell_plan.proxy_class(tables:, effect: row) == class
    })
  }
  let also_a_base =
    list.count(rows, fn(row) {
      spell_plan.proxy_class(tables:, effect: row)
      == spell_plan.ProxyNamesSpell4
      && is_a_base(tables:, number: row.data_bits00)
      && names_another_spell(tables:, number: row.data_bits00)
    })
  [
    #("Proxy rows in all", list.length(rows)),
    #("dataBits00 zero", in_class(spell_plan.ProxyNumberZero)),
    #("a Spell4 id", in_class(spell_plan.ProxyNamesSpell4)),
    #("a Spell4Base id only", in_class(spell_plan.ProxyNamesBaseOnly)),
    #("neither", in_class(spell_plan.ProxyNamesNeither)),
    #("a Spell4 id that is also another spell's Spell4Base id", also_a_base),
  ]
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn the_proxy_gap_text_takes_its_count_from_the_classification_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tags(["client_rows", "gaps"])
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let held =
    list.filter(spell_plan.gaps(), fn(entry) { entry.area == "Proxy children" })
  assert held != [] as "the gaps hold a Proxy children entry"
  let counts = measured_counts(tables:)
  list.each(held, fn(entry) {
    list.each(list.filter(counts, fn(count) { count.1 >= 100 }), fn(count) {
      assert !string.contains(entry.missing, int.to_string(count.1))
        && !string.contains(entry.missing, with_commas(number: count.1))
        as {
          "the gap text holds no typed count: it says the coverage run counts, and "
          <> count.0
          <> " is "
          <> int.to_string(count.1)
        }
    })
    assert string.contains(entry.missing, "coverage run")
      as "the gap text sends the reader to the coverage run for the counts"
  })
  let report = proxy_child.report(tables:)
  list.each(counts, fn(count) {
    assert string.contains(report, count.0 <> ": " <> int.to_string(count.1))
      as {
        "the coverage line holds the classification's count of "
        <> count.0
        <> ": "
        <> int.to_string(count.1)
      }
  })
}

// Reads the client's own tables, so the test runs alone in the client-suite part of
// `./check` (tag `client_rows`).
pub fn the_proxy_fact_records_exist_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let facts = fact_file.records()
  list.each(
    [
      "Spell4Effects.effectType.26", "Spell4Effects.effectType.26.base",
      "Spell4Effects.effectType.26.dataBits08", "0x1405eda10", "0x1407a1440",
      "0x1403d3520",
    ],
    fn(key) {
      assert fact_record.has_record(facts:, key:)
        as { "the fact file holds a record " <> key }
    },
  )
  let assert Ok(statement) =
    fact_file.statement(record: "Spell4Effects.effectType.26")
  list.each(measured_counts(tables:), fn(entry) {
    let number = with_commas(number: entry.1)
    let phrase = case entry.0 {
      "Proxy rows in all" -> "Of the " <> number <> " Proxy rows"
      "dataBits00 zero" -> number <> " hold 0 there"
      "a Spell4 id" -> number <> " hold a Spell4 id"
      "a Spell4Base id only" ->
        number <> " hold a number that is only a Spell4Base id"
      "neither" -> number <> " hold a number that is neither"
      _ ->
        number
        <> " of those numbers are also the Spell4Base id of a different spell"
    }
    assert string.contains(statement, phrase)
      as {
        "the statement of Spell4Effects.effectType.26 says the measured count of "
        <> entry.0
        <> ": \""
        <> phrase
        <> "\""
      }
  })
}
