//// The two attacks of a playable class (`genesis_prime/unit/spell/class_attack`). Expected
//// values come from these places.
//// - The client's chooser `0x140397740` (`opcode.0xe3`): the Class row's
////   `spell4IdAttackPrimary00` (+0x44) when the player's slot 16 holds an item, else
////   `spell4IdAttackUnarmed00` (+0x4c). The Class rows of the client's table give, for
////   Warrior 1, Engineer 2, ESPer 3, Medic 4, Stalker 5 and Spellslinger 7, the primary
////   and unarmed Spell4 ids written in `attacks`.
//// - "A missing row fails the load" (CLAUDE.md): a playable class whose attack spell has
////   no Spell4 row fails the tables' load.

import genesis_prime/data/table/class
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/unit/spell/class_attack
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table
import tools/owned_test
import unitest

/// Each playable class with its primary and unarmed Spell4 id.
const attacks = [
  #(1, 55_543, 26_434),
  #(2, 40_510, 40_595),
  #(3, 960, 40_595),
  #(4, 55_533, 26_434),
  #(5, 55_198, 26_434),
  #(7, 55_665, 26_434),
]

pub fn default_attack_spell_is_chosen_by_class_and_weapon_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(attacks, fn(row) {
    let #(class_id, primary, unarmed) = row
    let assert Ok(held) =
      class_attack.of_class(tables: fixture_tables.shared(), class_id:)
      as "the tables' load built the attacks of each playable class"
    assert class_attack.chosen(attacks: held, weapon: Some(Item2Id(81_351))).spell4_id.value
      == primary
      as {
        "0x140397740: class "
        <> int.to_string(class_id)
        <> " with an item in slot 16 casts its Class.spell4IdAttackPrimary00"
      }
    assert class_attack.chosen(attacks: held, weapon: None).spell4_id.value
      == unarmed
      as {
        "0x140397740: class "
        <> int.to_string(class_id)
        <> " with slot 16 empty casts its Class.spell4IdAttackUnarmed00"
      }
  })
}

pub fn every_playable_classs_attacks_plan_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(attacks, fn(row) {
    let #(class_id, primary, unarmed) = row
    let assert Ok(held) = class_attack.of_class(tables:, class_id:)
      as "the client's tables built the attacks of each playable class"
    assert held.primary.spell4_id.value == primary
    assert held.unarmed.spell4_id.value == unarmed
    assert result.is_ok(held.primary.plan)
      as {
        "class "
        <> int.to_string(class_id)
        <> "'s armed primary attack plans: "
        <> string.inspect(held.primary.plan |> result.map(fn(_) { Nil }))
      }
    assert result.is_ok(held.unarmed.plan)
      as {
        "class "
        <> int.to_string(class_id)
        <> "'s unarmed attack plans: "
        <> string.inspect(held.unarmed.plan |> result.map(fn(_) { Nil }))
      }
  })
}

/// The Class and Spell4 tables of the committed rows without the Spell4 row of this id,
/// loaded with the class attacks' requirements.
fn load_without(
  spell4_id spell4_id: Int,
) -> Result(table_store.Tables, table_store.LoadError) {
  use folder <- planted_table.in_folder([
    planted_table.file(
      class.schema,
      fixture_tables.committed_rows(class.schema),
    ),
    planted_table.file(
      spell4.schema,
      list.filter(fixture_tables.committed_rows(spell4.schema), fn(row) {
        case row {
          [planted_table.Integer(id), ..] -> id != spell4_id
          _ -> True
        }
      }),
    ),
  ])
  table_store.read(
    from: folder,
    entries: [class.entry(), spell4.entry()],
    requirements: class_attack.requirements(),
    derivations: [],
  )
}

pub fn playable_classes_have_both_attack_spells_test() -> Nil {
  use <- owned_test.run(120_000)
  assert load_without(spell4_id: 1) |> result.is_ok
    as "a load missing no attack spell's row loads"
  list.each(attacks, fn(row) {
    let #(class_id, primary, unarmed) = row
    assert load_without(spell4_id: primary)
      == Error(table_store.RowMissing(
        from_table: "Class",
        column: "spell4IdAttackPrimary00",
        to_table: "Spell4",
        id: primary,
      ))
      as {
        "a load without the primary attack's Spell4 row of class "
        <> int.to_string(class_id)
        <> " fails"
      }
    assert load_without(spell4_id: unarmed)
      == Error(table_store.RowMissing(
        from_table: "Class",
        column: "spell4IdAttackUnarmed00",
        to_table: "Spell4",
        id: unarmed,
      ))
      as {
        "a load without the unarmed attack's Spell4 row of class "
        <> int.to_string(class_id)
        <> " fails"
      }
  })
}
