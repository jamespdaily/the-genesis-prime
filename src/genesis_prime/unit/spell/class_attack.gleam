//// The two attacks of a playable class, which the client's auto-attack press casts
//// (0x00E3, `opcode.0xe3`).
//// - The client's chooser (`0x140397740`) reads the class's Class row: the spell
////   `spell4IdAttackPrimary00` when the player's equipped slot 16 holds an item, else
////   `spell4IdAttackUnarmed00`. The chooser also reads three counts of the
////   player's active crowd-control effects (words +0x308 Disarm, +0x318 Silence, +0x458
////   Subdue); the unarmed attack while disarmed or subdued is a listed gap.
//// - A class's two spells are planned as pressed abilities, once at the tables' load: a
////   playable class with no Class row fails the load, and a spell whose tree cannot be
////   planned is kept with the plan's error, so its press is refused.

import genesis_prime/data/gap
import genesis_prime/data/table/class
import genesis_prime/data/table/id.{type Item2Id, type Spell4Id, ClassId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/spell_plan.{type Spell}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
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
  [
    attack_requirement(
      column: "spell4IdAttackPrimary00",
      of: class.spell4_id_attack_primary00,
    ),
    attack_requirement(
      column: "spell4IdAttackUnarmed00",
      of: class.spell4_id_attack_unarmed00,
    ),
  ]
}

/// The Spell4 rows a column of the playable classes' Class rows names and the Spell4
/// table lacks; a class with no Class row is left to the Class requirement of
/// genesis_prime/character/character_state.
fn attack_requirement(
  column column: String,
  of attack_of: fn(class.Class) -> Spell4Id,
) -> table_store.Requirement {
  table_store.Requirement(
    from_table: "Class",
    column:,
    to_table: "Spell4",
    missing: fn(tables) {
      class_resource.playable_class_ids()
      |> list.filter_map(fn(class_id) {
        class.get(tables:, id: ClassId(class_id)) |> result.map(attack_of)
      })
      |> list.filter(fn(spell4_id) {
        result.is_error(spell4.get(tables:, id: spell4_id))
      })
      |> list.map(fn(spell4_id) { spell4_id.value })
    },
  )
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
  case weapon {
    Some(_) -> attacks.primary
    None -> attacks.unarmed
  }
}

/// What the auto-attack press does not mirror of the client's.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Default attack",
      missing: "the unarmed attack while disarmed or subdued: the client's chooser (0x140397740) counts the player's active crowd-control effects, +0x308 Disarm, +0x318 Silence and +0x458 Subdue, and for a primary of school 1 or 2 (every class's) picks the unarmed attack when Disarm or Subdue is active; Silence never changes the choice; the server holds no crowd-control counts and chooses by whether slot 16 holds an item alone",
    ),
    gap.Entry(
      area: "Default attack",
      missing: "a press at a tradeskill node: the client casts the tool's UseItem and sends no 0xE3, so the server has no node case",
    ),
    gap.Entry(
      area: "Default attack",
      missing: "a class attack strikes no creature the player holds: the Areas table has a row only for a spell of a level-1 ability tree, a class attack such as Spell4 26434 is in none, so the strike of its cast at a creature finds no area and hits no one",
    ),
    gap.Entry(
      area: "Default attack",
      missing: "a Proxy gated by a prerequisite of type 221 (the player's active ability bar holds, or does not hold, an ability): the cast does not read type 221, so a press of the Warrior's or the Stalker's attack starts the parent and no child, as the other four classes' attacks do",
    ),
    gap.Entry(
      area: "Default attack",
      missing: "the tier of an ability branch: the client resolves an ability to a Spell4 row at a tier (`GetSpellIdForTier`, 0x1407a1440), but the tier the player holds is not read, and a Proxy that names an ability is planned at tier 1 of its base, the server's inference, since the client never resolves these Proxies",
    ),
  ]
}
