//// The spell class the plan keeps (`genesis_prime/shared/spell/spell_plan`), which decides
//// whether the client's click on a buff icon is one the server takes. Expected values come
//// from these places.
//// - `opcode.0x802`: the sender 0x14039cda0 sends the click only when the spell record's word
////   +0xf8 is 14 or 36; that word is `Spell4Base.spellClass` (column offset 88,
////   `FillSpellRecord` 0x140568540, line 76). The client's names for the values are the
////   buff-bar flags `BuffNonDispelRightClickOk` (14), `BuffDispellable` (36),
////   `BuffNonDispellable` (37), `DebuffDispellable` (38) and `DebuffNonDispellable` (39).
//// - The rows are the client's own Spell4 and Spell4Base rows (the fixture holds a sample of
////   each class; the count is of the real tables, which `table_rows -- Spell4Base
////   spellClass=N` reads).

import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import support/client_tables
import support/spell_tables
import tools/owned_test
import unitest

pub fn spell_plan_reads_spell_class_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #(
      5725,
      spell_plan.BuffNonDispelRightClickOk,
      True,
      "Spell4 5725 of a class 14 base",
    ),
    #(4, spell_plan.BuffDispellable, True, "Spell4 4 of Spell4Base 4, class 36"),
    #(
      80_529,
      spell_plan.BuffNonDispellable,
      False,
      "Spell4 80529 (Sprint), class 37",
    ),
    #(
      4437,
      spell_plan.DebuffDispellable,
      False,
      "Spell4 4437 of a class 38 base",
    ),
    #(
      10_090,
      spell_plan.DebuffNonDispellable,
      False,
      "Spell4 10090 of a class 39 base",
    ),
  ]
  list.each(rows, fn(row) {
    let #(spell4_id, class, cancelable, why) = row
    let spell = spell_tables.client_spell(spell4_id:)
    assert spell.class == class as { why <> " is planned with its class" }
    assert spell_plan.cancelable_by_click(spell.class) == cancelable
      as { why <> ": the client sends a click only for class 14 and 36" }
  })
  assert spell_plan.spell_class_of(40) == spell_plan.OtherSpellClass(id: 40)
    as "a class the client's bar names no flag for keeps its number"
  assert !spell_plan.cancelable_by_click(spell_plan.OtherSpellClass(id: 40))
    as "and is not one the client sends a click for"
}

pub fn cancelable_spell_rows_count_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let classes =
    dict.from_list(
      list.map(spell4_base.all(tables), fn(base) {
        #(base.id, base.spell_class)
      }),
    )
  let cancelable =
    list.filter_map(spell4.all(tables), fn(row) {
      use class <- result.try(dict.get(classes, row.spell4_base_id_base_spell))
      case spell_plan.cancelable_by_click(spell_plan.spell_class_of(class)) {
        True -> Ok(#(class, row.spell4_base_id_base_spell))
        False -> Error(Nil)
      }
    })
  assert list.length(spell4.all(tables)) == 66_591
    as "Spell4.tbl holds 66,591 rows"
  assert list.length(cancelable) == 7973
    as "7,973 Spell4 rows are of a class 14 or 36 base: a change of the table changes this"
  assert list.count(cancelable, fn(row) { row.0 == 36 }) == 5111
    as "5,111 rows of class 36"
  assert list.count(cancelable, fn(row) { row.0 == 14 }) == 2862
    as "2,862 rows of class 14"
  let method_10 =
    list.count(cancelable, fn(row) {
      case spell4_base.get(tables:, id: Spell4BaseId(row.1)) {
        Ok(base) -> base.cast_method == 10
        Error(Nil) -> False
      }
    })
  assert method_10 == 49
    as { "49 of them are of castMethod 10, not " <> int.to_string(method_10) }
}
