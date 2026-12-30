//// Every UnlockMount row of the client's tables (Spell4Effects.effectType 125: dataBits00 is
//// the mount's spell), and what the server makes of it. Expected values come from these
//// places, all `table_rows` reads of the client's tables.
//// - 325 rows.
//// - Three rent their mount (durationTime not 0): the unlock spells 77357, 77503 and 80223,
////   whose items give their mount for that time.
//// - 65448 names Spell4 65447, which has no Spell4 row.
//// - Six unlock spells have a row beside the UnlockMount one that no rule plays: 81982, 82865
////   and 83475 (type 92) and 85504, 86989 and 87055 (type 123).
//// - No ItemSpecial row casts the unlock spell 87228.
//// - Each of the 317 item spells that give a mount has one such row, so it gives one mount: the
////   character's spend (`item_step.spend_asked`) asks the store for all an item gives.

import genesis_prime/data/table/id.{ItemSpecialId, Spell4Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/spell/shortcut_spell
import gleam/int
import gleam/list
import gleam/set
import support/client_tables
import tools/owned_test
import unitest

const unlock_mount = 125

type Given {
  /// The row's mount is planned with its ride, and the item that casts the row's spell
  /// teaches it.
  GivesAPlannedMount
  /// The row's mount is planned, and no item casts the row's spell, so nothing gives it.
  CastByNoItem
  MountWithoutASpell
  SpellNotPlayed
  NotPlanned
}

fn given(tables tables: table_store.Tables, row row: Spell4Effects) -> Given {
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let mount = spell4.get(tables:, id: Spell4Id(row.data_bits00))
  let item_spell =
    shortcut_spell.item_spell_of(shortcuts:, spell4_id: row.spell_id)
  case mount {
    Ok(_) -> {
      let planned = spell_plan.plans_mount(tables:, spell4_id: row.data_bits00)
      case item_spell, planned {
        shortcut_spell.NotBuilt(..), _ -> SpellNotPlayed
        shortcut_spell.PlayedOnUser(gives:, ..), True ->
          case gives.collected == [row.data_bits00] {
            True -> GivesAPlannedMount
            False -> NotPlanned
          }
        shortcut_spell.OnAUnit, True -> CastByNoItem
        _, _ -> NotPlanned
      }
    }
    Error(Nil) -> MountWithoutASpell
  }
}

pub fn every_unlock_mount_row_but_the_named_gives_a_planned_mount_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows =
    spell4_effects.all(tables)
    |> list.filter(fn(row) { row.effect_type == unlock_mount })
  let classed =
    list.map(rows, fn(row) { #(row.spell_id, given(tables:, row:)) })
  let spells = fn(class) {
    list.filter_map(classed, fn(one) {
      case one.1 == class {
        True -> Ok(one.0)
        False -> Error(Nil)
      }
    })
    |> list.sort(by: int.compare)
  }
  assert list.filter(rows, fn(row) { row.duration_time > 0 })
    |> list.map(fn(row) { row.spell_id })
    |> list.sort(by: int.compare)
    == [77_357, 77_503, 80_223]
    as "the rows that rent their mount"
  assert spells(NotPlanned) == []
  assert spells(MountWithoutASpell) == [65_448]
  assert spells(SpellNotPlayed)
    == [81_982, 82_865, 83_475, 85_504, 86_989, 87_055]
  assert spells(CastByNoItem) == [87_228]
  assert #(list.length(rows), list.length(spells(GivesAPlannedMount)))
    == #(325, 317)

  // Every item that casts one of these spells holds a charge, so a use takes it.
  let unlocks = set.from_list(list.map(rows, fn(row) { row.spell_id }))
  let chargeless =
    item2.all(tables)
    |> list.filter(fn(item) {
      case
        item_special.get(tables:, id: ItemSpecialId(item.item_special_id00))
      {
        Ok(special) -> set.contains(unlocks, special.spell4_id_on_activate)
        Error(Nil) -> False
      }
    })
    |> list.filter(fn(item) {
      item_property.max_charges(tables:, item2_id: item.id) == Ok(0)
    })
  assert chargeless == []
}
