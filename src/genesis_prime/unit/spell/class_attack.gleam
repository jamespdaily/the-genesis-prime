//// The two attacks of a playable class, which the client's auto-attack press casts
//// (0x00E3, `opcode.0xe3`).
//// - The client's chooser (`0x140397740`) reads the class's Class row: the spell
////   `spell4IdAttackPrimary00` when the player's equipped slot 16 holds an item, else
////   `spell4IdAttackUnarmed00`. The three unnamed player states the chooser also reads
////   (words +0x308, +0x318 and +0x458) are a listed gap.
//// - A class's two spells are planned as pressed abilities, once at the tables' load: a
////   playable class with no Class row fails the load, and a spell whose tree cannot be
////   planned is kept with the plan's error, so its press is refused.

import genesis_prime/data/table/class
import genesis_prime/data/table/id.{type Item2Id, type Spell4Id, ClassId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/spell_plan.{type Spell}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result

/// A class's two attacks.
pub type Attacks {
  Attacks(primary: Attack, unarmed: Attack)
}

/// One attack spell: its id, and its plan, or the error that says what the server cannot
/// build of its tree (a vital it does not read, a spell the client's table lacks), which
/// refuses its press.
pub type Attack {
  Attack(spell4_id: Spell4Id, plan: Result(Spell, spell_plan.PlanError))
}

const key: table_store.DerivedKey(Dict(Int, Attacks)) =
  table_store.DerivedKey("ClassAttack")

/// The load's check that each playable class has a Class row and that its two attack
/// spells have Spell4 rows.
pub fn requirements() -> List(table_store.Requirement) {
  []
}

/// The attacks of each playable class as a value the tables' load builds once.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key:, build: fn(tables) {
    let sources = spell_plan.sources_of(tables:)
    list.try_map(class_resource.playable_class_ids(), fn(class_id) {
      use row <- result.try(
        class.get(tables:, id: ClassId(class_id))
        |> result.replace_error(
          "the Class table has no row " <> int.to_string(class_id),
        ),
      )
      let planned = fn(spell4_id: Spell4Id) {
        Attack(
          spell4_id:,
          plan: spell_plan.ability_alone(
            tables:,
            sources:,
            spell4_id: spell4_id.value,
          ),
        )
      }
      Ok(#(
        class_id,
        Attacks(
          primary: planned(class.spell4_id_attack_primary00(row)),
          unarmed: planned(class.spell4_id_attack_unarmed00(row)),
        ),
      ))
    })
    |> result.map(dict.from_list)
  })
}

/// The attacks of the class, or Error when it is not a playable class.
pub fn of_class(
  tables tables: table_store.Tables,
  class_id class_id: Int,
) -> Result(Attacks, Nil) {
  table_store.derived(tables:, key:)
  |> dict.get(class_id)
}

/// The attack the press casts: the primary one with an item in slot 16, else the
/// unarmed one.
pub fn chosen(
  attacks attacks: Attacks,
  weapon weapon: Option(Item2Id),
) -> Attack {
  weapon
  |> option.map(fn(_) { attacks.unarmed })
  |> option.unwrap(attacks.unarmed)
}
