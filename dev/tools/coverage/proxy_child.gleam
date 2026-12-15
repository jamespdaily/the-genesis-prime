//// The coverage measure's Proxy section: the Proxy rows by what their dataBits00 names
//// (`genesis_prime/shared/spell/spell_plan.proxy_class`), and the rows the plan refuses.
////
//// ```
//// Spell4Effects rows of type 26 ─▶ proxy_class ─▶ counts by class ─▶ the Proxy children gap
////                                 └─ dataBits08 0 and no Spell4 row ─▶ listed (plan: NoRow)
//// ```
////
//// - **The client has no ambiguous class.** Both of its readers of a Proxy's dataBits00 take it
////   as a Spell4 id, so a number that is also a Spell4Base id is counted inside "a Spell4 id"
////   and again on its own line (`Spell4Effects.effectType.26`).
//// - **A row with dataBits08 1 is the server's own reading** (the tier 1 of the Spell4Base,
////   a marked guess: no client code reads dataBits08), counted apart.

import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// Whether a Spell4 row of another Spell4Base has this number as its id and a Spell4Base row
/// has it too.
fn spell4_id_and_other_base_id(
  tables tables: store.Tables,
  number number: Int,
) -> Bool {
  case spell4.get(tables:, id: Spell4Id(number)) {
    Ok(row) ->
      row.spell4_base_id_base_spell != number
      && result.is_ok(spell4_base.get(tables:, id: Spell4BaseId(number)))
    Error(Nil) -> False
  }
}

/// Whether a Proxy row of this class is refused when the plan reaches it: dataBits08 0 and a
/// number no Spell4 row holds, which the client's readers find no spell for (`NoRow` of
/// Spell4).
fn is_refused(
  class class: spell_plan.ProxyClass,
  row row: Spell4Effects,
) -> Bool {
  case class {
    spell_plan.ProxyNamesBaseOnly | spell_plan.ProxyNamesNeither ->
      !spell_plan.proxy_names_a_base(effect: row)
    spell_plan.ProxyNumberZero | spell_plan.ProxyNamesSpell4 -> False
  }
}

/// The section's text: the counts of each class, the rows read as a Spell4Base, and the rows
/// the plan refuses.
pub fn report(tables tables: store.Tables) -> String {
  let classed =
    spell4_effects.all(tables)
    |> list.filter(fn(row) { row.effect_type == 26 })
    |> list.map(fn(row) { #(row, spell_plan.proxy_class(tables:, effect: row)) })
  let rows = list.map(classed, fn(entry) { entry.0 })
  let in_class = fn(class) {
    list.count(classed, fn(entry) { entry.1 == class })
  }
  let line = fn(label: String, count: Int) {
    "- " <> label <> ": " <> int.to_string(count)
  }
  let refused =
    list.filter_map(classed, fn(entry) {
      case is_refused(class: entry.1, row: entry.0) {
        True -> Ok(entry.0)
        False -> Error(Nil)
      }
    })
    |> list.sort(fn(first, second) { int.compare(first.id, second.id) })
  string.join(
    [
      "Proxy rows by what dataBits00 names (Spell4Effects effectType 26; the client's readers 0x1403d3520 and 0x1405eda10 take it as a Spell4 id):",
      line("Proxy rows in all", list.length(rows)),
      line("dataBits00 zero", in_class(spell_plan.ProxyNumberZero)),
      line("a Spell4 id", in_class(spell_plan.ProxyNamesSpell4)),
      line(
        "a Spell4 id that is also another spell's Spell4Base id",
        list.count(rows, fn(row) {
          spell4_id_and_other_base_id(tables:, number: row.data_bits00)
        }),
      ),
      line("a Spell4Base id only", in_class(spell_plan.ProxyNamesBaseOnly)),
      line("neither", in_class(spell_plan.ProxyNamesNeither)),
      line(
        "dataBits08 1, read as the tier 1 of the Spell4Base (a guess, no client code reads dataBits08)",
        list.count(rows, fn(row) { spell_plan.proxy_names_a_base(effect: row) }),
      ),
      "Refused with NoRow when a plan reaches them (dataBits08 0, a number no Spell4 row holds; what retail does is not known), "
        <> int.to_string(list.length(refused))
        <> " rows: "
        <> string.join(
        list.map(refused, fn(row) {
          "Spell4Effects "
          <> int.to_string(row.id)
          <> " (number "
          <> int.to_string(row.data_bits00)
          <> ")"
        }),
        ", ",
      ),
    ],
    "\n",
  )
}
