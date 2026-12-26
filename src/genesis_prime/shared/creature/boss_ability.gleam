//// What a boss strikes with and casts, as the content load reads it (the boss_ability table,
//// genesis_prime/root/content/boss_ability), checks, and what the boss's kind holds of it
//// (genesis_prime/shared/creature/creature_kind `select`). The client names no spell for a
//// creature and no time a cast is made at, so each row is a server choice.
////
//// ```
//// boss_ability rows ─▶ refusals(rows, kind_creature_ids, tables) ─▶ Refusal(table: "boss_ability", row: RowId(creature_id), rule)
//// creature_kind.select ─▶ auto_attack_rows(kit), specials_of(kit) ─▶ the boss's Kind
//// ```
////
//// - **The table is the boss's alone.** A creature with a row takes its auto-attacks and its
////   specials from these rows: its `creature_special` and `creature_auto_attack` rows are
////   still checked and not used. With no auto row it keeps its kind's attack.
//// - **One set of checks.** A special row is checked as a `creature_special` row is, with the
////   rows a boss's cast leaves out (`creature_attack.BossKit`), and an auto row as a
////   `creature_auto_attack` row is. On its own the table refuses a spell listed twice for a
////   creature, two rows of a slot in one place and a health window that holds no health.

import genesis_prime/data/gap
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import gleam/set.{type Set}

/// The table's name in a refusal.
pub const table = "boss_ability"

/// Whether a row is an auto-attack, struck in turn, or a special, cast on a timetable.
pub type Slot {
  Auto
  Special
}

/// One row of the boss_ability table as the load reads it: the Creature2 id, the Spell4, its
/// slot and place among the creature's rows of that slot and, for a special, the time from a
/// fight's start before its first cast, its cooldown from a cast's start, and the health, in
/// percent, above which and at most which it is cast.
pub type Row {
  Row(
    creature_id: Int,
    spell4_id: Int,
    slot: Slot,
    order_index: Int,
    first_ms: Int,
    every_ms: Int,
    health_above: Int,
    health_at_most: Int,
  )
}

/// Each row the load refuses, with its sentence, in the rows' order. `kind_creature_ids` are
/// the Creature2 ids of the creature_kind rows (`creature_auto_attack.refusal_of`).
pub fn refusals(
  rows rows: List(Row),
  kind_creature_ids kind_creature_ids: Set(Int),
  tables tables: table_store.Tables,
) -> List(#(Row, String)) {
  case rows {
    [] -> []
    _ -> {
      let sources = spell_plan.sources_of(tables:)
      let #(_, refused) =
        list.fold(rows, #([], []), fn(found, row) {
          let #(before, refused) = found
          let refused = case
            refusal_of(row:, before:, kind_creature_ids:, tables:, sources:)
          {
            Ok(rule) -> [#(row, rule), ..refused]
            Error(Nil) -> refused
          }
          #([row, ..before], refused)
        })
      list.reverse(refused)
    }
  }
}

/// The first rule the row breaks, or `Error(Nil)` for a row the load takes: `before` are the
/// rows ahead of it.
fn refusal_of(
  row row: Row,
  before before: List(Row),
  kind_creature_ids kind_creature_ids: Set(Int),
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
) -> Result(String, Nil) {
  let named =
    "Spell4 "
    <> int.to_string(row.spell4_id)
    <> " of Creature2 "
    <> int.to_string(row.creature_id)
  let same_spell = fn(other: Row) {
    other.creature_id == row.creature_id && other.spell4_id == row.spell4_id
  }
  let same_place = fn(other: Row) {
    other.creature_id == row.creature_id
    && other.slot == row.slot
    && other.order_index == row.order_index
  }
  let window_holds_a_health =
    row.health_above >= 0
    && row.health_above < row.health_at_most
    && row.health_at_most <= 100
  case
    list.any(before, same_spell),
    list.any(before, same_place),
    window_holds_a_health
  {
    True, _, _ -> Ok(named <> " is listed twice")
    False, True, _ ->
      Ok(
        named
        <> " takes order_index "
        <> int.to_string(row.order_index)
        <> " of another "
        <> case row.slot {
          Auto -> "auto-attack"
          Special -> "special"
        },
      )
    False, False, False ->
      Ok(
        "the health window of "
        <> named
        <> ", above "
        <> int.to_string(row.health_above)
        <> " and at most "
        <> int.to_string(row.health_at_most)
        <> " per cent, holds no health",
      )
    False, False, True ->
      case row.slot {
        Auto ->
          creature_auto_attack.refusal_of(
            row: auto_attack_row(row:),
            tables:,
            kind_creature_ids:,
          )
        Special ->
          creature_special.refusal_of(
            row: creature_special.Row(
              creature_id: row.creature_id,
              spell4_id: row.spell4_id,
              order_index: row.order_index,
              cooldown_ms: row.every_ms,
            ),
            tables:,
            sources:,
            reading: creature_attack.BossKit,
          )
      }
  }
}

fn auto_attack_row(row row: Row) -> creature_auto_attack.Row {
  creature_auto_attack.Row(
    creature_id: row.creature_id,
    spell4_id: row.spell4_id,
    order_index: row.order_index,
  )
}

/// The auto rows as `creature_auto_attack` rows, for the kind's attack and alternates.
pub fn auto_attack_rows(
  rows rows: List(Row),
) -> List(creature_auto_attack.Row) {
  list.filter_map(rows, fn(row) {
    case row.slot {
      Auto -> Ok(auto_attack_row(row:))
      Special -> Error(Nil)
    }
  })
}

/// The specials of the rows of one creature, in `order_index` order.
pub fn specials_of(
  rows rows: List(Row),
  creature_id creature_id: Int,
) -> List(creature_special.Ref) {
  rows
  |> list.filter(fn(row) {
    row.creature_id == creature_id && row.slot == Special
  })
  |> list.sort(fn(first, second) {
    int.compare(first.order_index, second.order_index)
  })
  |> list.map(fn(row) {
    creature_special.Ref(
      spell4_id: row.spell4_id,
      cooldown_ms: row.every_ms,
      first_ms: row.first_ms,
      health_above: row.health_above,
      health_at_most: row.health_at_most,
      reading: creature_attack.BossKit,
    )
  })
}

/// One `creature_special` row for each creature with a kit, so the guess of the creatures' own
/// attacks reads a boss as one that holds its attacks (`creature_attack_guess`).
pub fn armed_rows(rows rows: List(Row)) -> List(creature_special.Row) {
  list.map(creature_ids(rows:), fn(creature_id) {
    creature_special.Row(
      creature_id:,
      spell4_id: 0,
      order_index: 0,
      cooldown_ms: 0,
    )
  })
}

/// The creatures with a kit, each once.
pub fn creature_ids(rows rows: List(Row)) -> List(Int) {
  list.map(rows, fn(row) { row.creature_id }) |> list.unique
}

/// What the bosses' kits leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Boss fights",
      missing: "a boss's cast goes without its RavelSignal, FacilityModification and SpellForceRemove rows and its state rows of no duration: Buck (Spell4 40118) removes no cast and knocks nobody back",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "a boss casts no spell that needs a child cast, periodic damage, a summon or a target gate the server does not read, so Forgemaster Trogun has no special",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "a boss has no action at a change of health but the specials it may cast there: no phase, no invulnerable or stationary time, no random target, no adds, no barks, no door shut in the fight and no leash of its own",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "the time a boss first casts a spell and the time between two casts are guesses, as are the health window of Tether and the order of two specials",
    ),
  ]
}
