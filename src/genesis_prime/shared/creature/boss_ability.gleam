//// What a boss strikes with and casts, as the content load reads it (the boss_ability table,
//// genesis_prime/root/content/boss_ability), checks, and what the boss's kind holds of it
//// (genesis_prime/shared/creature/creature_kind `select`). The client names no spell for a
//// creature and no time a cast is made at, so each row is a server choice.
////
//// ```
//// boss_ability rows ─▶ refusals(rows, kind_creature_ids, tables, sources) ─▶ Refusal(table: "boss_ability", row: RowId(creature_id), rule)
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
import gleam/bool
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// The auto-attacks of no cast time that strike every player in their drawn cone, not their
/// target alone: Grond's Bite and Chomp.
const cone_autos = [37_281, 37_282]

/// Whether the auto-attack `spell4_id` strikes every player in its drawn cone.
pub fn strikes_its_cone(spell4_id spell4_id: Int) -> Bool {
  list.contains(cone_autos, spell4_id)
}

/// The table's name in a refusal.
pub const table = "boss_ability"

/// Whether a row is an auto-attack, struck in turn, or a special, cast on a timetable. A
/// special holds the time from a fight's start before its first cast, its cooldown from a
/// cast's start, and the health, in percent, above which and at most which it is cast.
pub type Slot {
  Auto
  Special(first_ms: Int, every_ms: Int, health_above: Int, health_at_most: Int)
}

/// One row of the boss_ability table as the load reads it: the Creature2 id, the Spell4, its
/// slot and its place among the creature's rows of that slot.
pub type Row {
  Row(creature_id: Int, spell4_id: Int, slot: Slot, order_index: Int)
}

/// Each row the load refuses, with its sentence, in the rows' order. `kind_creature_ids` are
/// the Creature2 ids of the creature_kind rows (`creature_auto_attack.refusal_of`), and
/// `sources` the plan's rows (`spell_plan.sources_of`).
pub fn refusals(
  rows rows: List(Row),
  kind_creature_ids kind_creature_ids: Set(Int),
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
) -> List(#(Row, String)) {
  list.map_fold(rows, [], fn(before, row) {
    let refused =
      refusal_of(row:, rows:, before:, kind_creature_ids:, tables:, sources:)
      |> result.map(fn(rule) { #(row, rule) })
    #([row, ..before], refused)
  }).1
  |> result.values
}

/// The first rule the row breaks, or `Error(Nil)` for a row the load takes: `before` are the
/// rows ahead of it.
fn refusal_of(
  row row: Row,
  rows rows: List(Row),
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
    && slot_name(other.slot) == slot_name(row.slot)
    && other.order_index == row.order_index
  }
  case list.any(before, same_spell), list.any(before, same_place) {
    True, _ -> Ok(named <> " is listed twice")
    False, True ->
      Ok(
        named
        <> " takes order_index "
        <> int.to_string(row.order_index)
        <> " of another "
        <> slot_name(row.slot),
      )
    False, False ->
      case row.slot {
        Auto ->
          creature_auto_attack.refusal_of(
            row: auto_attack_row(row:),
            tables:,
            kind_creature_ids:,
          )
        Special(every_ms:, health_above:, health_at_most:, ..) -> {
          use <- bool.guard(
            when: health_above < 0
              || health_above >= health_at_most
              || health_at_most > 100,
            return: Ok(
              "the health window of "
              <> named
              <> ", above "
              <> int.to_string(health_above)
              <> " and at most "
              <> int.to_string(health_at_most)
              <> " per cent, holds no health",
            ),
          )
          creature_special.refusal_of(
            row: creature_special.Row(
              creature_id: row.creature_id,
              spell4_id: row.spell4_id,
              order_index: row.order_index,
              cooldown_ms: every_ms,
            ),
            tables:,
            sources:,
            reading: reading_of(rows:, creature_id: row.creature_id),
          )
        }
      }
  }
}

fn slot_name(slot slot: Slot) -> String {
  case slot {
    Auto -> "auto-attack"
    Special(..) -> "special"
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
      Special(..) -> Error(Nil)
    }
  })
}

/// How the load reads a spell of this creature's kit.
pub fn reading_of(
  rows rows: List(Row),
  creature_id creature_id: Int,
) -> creature_attack.Reading {
  creature_attack.BossKit(
    casts: list.filter_map(rows, fn(row) {
      case row.creature_id == creature_id {
        True -> Ok(row.spell4_id)
        False -> Error(Nil)
      }
    }),
  )
}

/// The specials of one creature's rows, in `order_index` order.
pub fn specials_of(rows rows: List(Row)) -> List(creature_special.Ref) {
  rows
  |> list.sort(fn(first, second) {
    int.compare(first.order_index, second.order_index)
  })
  |> list.filter_map(fn(row) {
    case row.slot {
      Special(first_ms:, every_ms:, health_above:, health_at_most:) ->
        Ok(creature_special.Ref(
          spell4_id: row.spell4_id,
          cooldown_ms: every_ms,
          first_ms:,
          health_above:,
          health_at_most:,
          reading: reading_of(rows:, creature_id: row.creature_id),
        ))
      Auto -> Error(Nil)
    }
  })
}

/// `special_rows` with one more for each creature with a kit, for the guess of the creatures'
/// own attacks (`creature_attack_guess`), which so reads a boss as a creature with a special:
/// one that fights. A boss's kind takes no guessed attack (`creature_kind`).
pub fn with_armed(
  special_rows special_rows: List(creature_special.Row),
  boss_rows boss_rows: List(Row),
) -> List(creature_special.Row) {
  list.append(
    special_rows,
    list.map(creature_ids(rows: boss_rows), fn(creature_id) {
      creature_special.Row(
        creature_id:,
        spell4_id: 0,
        order_index: 0,
        cooldown_ms: 0,
      )
    }),
  )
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
      missing: "a boss's cast goes without its RavelSignal, FacilityModification and SpellForceRemove rows and its state rows of no duration: Buck (Spell4 40118) removes no cast, Volcanic Strike (Spell4 51970) shakes no camera, and Buck, Headbutt (Spell4 40117), Bellow (by its child, Spell4 50232) and Sand Blast (Spell4 48829) knock nobody back",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "a boss casts no spell that needs periodic damage, a summon or a target gate the server does not read: Forgemaster's Call (Spell4 52512) summons no Flame Sphere, and Trogun casts no Flame Sphere Explosion (Spell4 58767), Exanite Shards (Spell4 51860) or Exanite Weapon (Spell4 52521); Drokk casts no Tracking Beacon (Spell4 39293) or Lockdown (Spell4 63143); Grond casts no Scratch Itch (Spell4 58769)",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Grond casts no Mutilate (Spell4 37223): its telegraphs stand on two units, which no area the server reads serves",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "a boss's forced move on a player it strikes is left out: Thrash's spin (Spell4 40109) moves no one, Pulverize (Spell4 36283), Scab Stab (Spell4 41443) and Blast Force (Spell4 36172) knock or throw nobody, and Harpoon (Spell4 31283) pulls no one",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "a boss's cast names his current target as its target whatever its targeting kind, where the client picks the caster for kinds 0, 2, 6 and 7 (0x14055bdc0), so the circle of Bellow (Spell4 37585) and of Spell4 38458, 38459, 38461 and 42345 is drawn and strikes around the target and not around the boss",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "a boss casts no aura that ticks on who stands inside it, and the unit his field stands at casts nothing itself: Rayna's Smoldering (Spell4 42323), Drokk's Suppression Field (Spell4 63131) and Mordechai's Molten Gold (Spell4 38567)",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Gurka casts no second Arcane Bolt (Spell4 63505)",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Molten Rain (Spell4 41016) sets no one burning: its child (Spell4 63270) is periodic damage, which no creature's strike carries",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Debilitating Barrage (Spell4 70217) puts no debuff on anyone: its child (Spell4 41853) changes properties, which no creature's strike carries",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Thunderfoot casts no second Thunder Pound (Spell4 40909), grows no mushrooms or spores and does not jump over his tremor, and Seismic Tremor (Spell4 36437) strikes a jumping player too",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Octog casts no Monkey Drop Pod (Spell4 41455), Mordechai fires no terraformer laser and places no turret with his Turret Grenade (Spell4 39493)",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "nothing shows that Octog casts Spell4 52790, at whose pace of 12 s he throws his Ink Bomb (Spell4 36613), so that time and the 14 s before the first bomb are guesses; his Ink Shield (Spell4 41872) and its Squirgs are missing",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Octog throws his Ink Bomb (Spell4 36613) with no cast in progress, which its row asks for (Prerequisite 18228), and the cast ends at its go, so what its icon shows on the target ends too",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "the Ink Bomb (Spell4 36613) draws no circle: it has no area row, and its circle has no end time and would mark a spot with no harm in it",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Octog throws the Ink Bomb at his current target, its first pool does not wait for the missile, and its blind, a Veteran row, is not cast",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Stormtalon's storm (Spell4 39825) asks for no stacks of Static Charge",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Tugga casts no Magma Totems, Into the Stew, Meat Wave or Devour Flesh, and Gruh'ar casts no Roundhouse (Spell4 63673) or Fatal Shot (Spell4 63677)",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Mordechai's auto-attacks (Spell4 38458 and 38459) strike their target alone and not their cone",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "an NpcExecutionDelay row of a boss's cast that does not name its last go holds him for nothing, as in Pulverize (Spell4 36283), Vicious Barrage (Spell4 38465), Molten Rain (Spell4 41016) and Stormtalon's storm (Spell4 39825)",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Vicious Barrage (Spell4 38465) has telegraphs and no area row, so its own 0x7ff places nothing for them: whether the client draws them is open",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "an ordinary creature's area prerequisite (Spell4.prerequisiteIdAoeTarget) is not read",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Selene does not cast Shadow Whip (Spell4 63614): its pull is a child cast's (Spell4 63598), so no player is pulled",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Stormtalon does not strike with his second auto-attack (Spell4 39580), whose effects are the first's, since it has a cast time of 483 ms",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "Grond's two auto-attacks (Spell4 37281 and 37282) draw a cone of 18 m for 800 ms, and the server strikes as the cone appears: a player cannot step out of it",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "a boss has no action at a change of health but the specials it may cast there: no phase, no invulnerable or stationary time, no random target (Pulverize, Harpoon, Scab Stab, Big Bang and Dead Eye take the current target), no adds, no barks, no door shut in the fight and no leash of its own",
    ),
    gap.Entry(
      area: "Boss fights",
      missing: "the time a boss first casts a spell and the time between two casts are guesses, as are the health window of Tether and the order of two specials",
    ),
  ]
}
