//// The damage row of an activate spell that destroys the unit the player pressed
//// (genesis_prime/shared/spell/activate): damage on that unit alone that takes all of its
//// maximum health by itself. Expected values come from the client's Spell4Effects, Creature2
//// and Spell4 tables.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/spell/activate.{Planned, UsedUnitDespawn}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import support/client_tables
import support/fixture_tables
import support/planted_table.{type Cell, Float, Integer}
import support/whole_data
import tools/owned_test
import unitest

/// Spell4 35719 "Q5583 - Custom Activate", the press of Creature2 24255 and 24452.
const sabotage_spell = 35_719

/// Its damage row: parameter type 7 (the target's maximum health) times 2.0, after 3,000 ms.
const damage_row = 104_399

/// What the plan of a spell makes of its damage row.
type Reading {
  /// The used unit dies this long after the go, by the row of this id.
  Destroys(effect_id: Int, delay_ms: Int)
  /// The row is left out and named, and the use of the unit stands.
  LeftOut
  /// The spell is refused: the row reaches past the used unit alone.
  Refused
}

pub fn a_press_that_takes_all_health_destroys_the_used_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  let half = #("parameterValue00", Float(0.5))
  list.each(
    [
      #("Spell4 35719 as the client holds it", [], [], Destroys(104_399, 3000)),
      #("half of the maximum health", [half], [], LeftOut),
      #(
        "behind a caster apply prerequisite",
        [#("prerequisiteIdCasterApply", Integer(20_210))],
        [],
        LeftOut,
      ),
      #(
        "behind a target apply prerequisite",
        [#("prerequisiteIdTargetApply", Integer(20_210))],
        [],
        Refused,
      ),
      #("damage that ticks", [#("tickTime", Integer(1000))], [], LeftOut),
      #("aimed at the area too", [#("targetFlags", Integer(6))], [], Refused),
      #(
        "two shares of one half in the row",
        [
          half,
          #("parameterType01", Integer(7)),
          #("parameterValue01", Float(0.5)),
        ],
        [],
        Destroys(104_399, 3000),
      ),
      #(
        "two rows of one half: the unit dies when they add up, at the later row",
        [half],
        [#(999_098, [half, #("delayTime", Integer(4000))])],
        Destroys(999_098, 4000),
      ),
    ],
    fn(row) {
      let #(name, changes, added, expected) = row
      assert reading_of(changes:, added:) == expected as name
    },
  )
  a_row_with_no_health_share_stays_left_out()
}

/// A row with no share of the target's health, the auto-attack's (Spell4Effects 2809 of
/// Spell4 1810), stays left out when a tank's column names its spell.
fn a_row_with_no_health_share_stays_left_out() -> Nil {
  fixture_tables.changed(
    table: "Creature2",
    id: 24_255,
    with: [#("spell4IdActivate00", Integer(1810))],
    body: fn(tables) {
      let assert Ok(Planned(despawns:, dropped:, ..)) =
        activate.planned_of(
          activations: activate.activations(tables:),
          spell4_id: 1810,
        )
        as "the spell is planned"
      assert despawns == []
      assert list.map(dropped.left_out, fn(row) { row.effect_id })
        == [Spell4EffectsId(2809)]
    },
  )
}

/// What the plan of Spell4 35719 reads once its damage row has these cells changed and these
/// copies of the changed row are added.
fn reading_of(
  changes changes: List(#(String, Cell)),
  added added: List(#(Int, List(#(String, Cell)))),
) -> Reading {
  let assert Ok(changed) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Spell4Effects",
      id: damage_row,
      with: changes,
    )
  let rows =
    list.fold(added, changed, fn(rows, one) {
      let assert Ok(rows) =
        fixture_tables.add(
          rows:,
          table: "Spell4Effects",
          copy_of: damage_row,
          id: one.0,
          with: one.1,
        )
      rows
    })
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  case
    activate.planned_of(
      activations: activate.activations(tables:),
      spell4_id: sabotage_spell,
    )
  {
    Ok(Planned(spell:, despawns:, dropped:, ..)) -> {
      let held =
        list.map(spell.effects, fn(effect) { effect.effect_id.value })
        |> list.filter(fn(id) { id == damage_row })
      let left =
        list.map(dropped.left_out, fn(row) { row.effect_id.value })
        |> list.filter(fn(id) { id == damage_row })
      assert held == [] as "no go applies the row as a strike's damage"
      case despawns {
        [UsedUnitDespawn(effect_id:, delay_ms:, end: activate.Dies)] -> {
          assert left == [] as "a row that destroys is not left out too"
          Destroys(effect_id.value, delay_ms)
        }
        [] -> {
          assert left == [damage_row] as "a row that does not is named"
          LeftOut
        }
        _ -> panic as "the spell holds no removal row"
      }
    }
    Ok(activate.NoSpell4Row) | Ok(activate.CannotBePlanned(..)) | Error(Nil) ->
      Refused
  }
}

/// Every spell a creature's activate column names that destroys the used unit: the spell, the
/// delay in milliseconds and the creatures.
const destroyed_by_their_press = [
  #(31_153, 2000, [24_444]),
  #(35_719, 3000, [24_255, 24_452]),
  #(35_732, 2000, [
    29_512,
    29_578,
    29_579,
    29_581,
    29_582,
    29_583,
    29_585,
    29_586,
    29_587,
  ]),
  #(42_636, 1850, [41_984, 43_929]),
  #(42_712, 2250, [35_044]),
  #(44_601, 0, [45_530]),
  #(61_456, 500, [55_048]),
  #(72_385, 100, [26_400]),
  #(72_399, 3950, [62_712]),
]

pub fn the_creatures_a_press_destroys_are_the_listed_ones_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let activations = activate.activations(tables:)
  let found =
    creature2.all(tables)
    |> list.fold(dict.new(), fn(found, row) {
      activate.creature_of(row:).columns
      |> list.map(fn(column) { column.spell4_id })
      |> list.unique
      |> list.fold(found, fn(found, spell4_id) {
        case activate.planned_of(activations:, spell4_id:) {
          Ok(Planned(despawns:, ..)) ->
            list.fold(despawns, found, fn(found, read) {
              case read.end {
                activate.Dies ->
                  dict.upsert(found, #(spell4_id, read.delay_ms), fn(held) {
                    [row.id, ..option.unwrap(held, [])]
                  })
                activate.Leaves -> found
              }
            })
          Ok(activate.NoSpell4Row)
          | Ok(activate.CannotBePlanned(..))
          | Error(Nil) -> found
        }
      })
    })
    |> dict.to_list
    |> list.map(fn(one) {
      let #(#(spell4_id, delay_ms), creatures) = one
      #(spell4_id, delay_ms, list.sort(creatures, int.compare))
    })
    |> list.sort(fn(a, b) {
      order.break_tie(int.compare(a.0, b.0), int.compare(a.1, b.1))
    })
  assert found == destroyed_by_their_press
  let by_an_item =
    item_property.spells_on_activate(tables:)
    |> list.filter(fn(spell4_id) {
      case activate.planned_of(activations:, spell4_id:) {
        Ok(Planned(despawns:, ..)) ->
          list.any(despawns, fn(read) { read.end == activate.Dies })
        Ok(activate.NoSpell4Row)
        | Ok(activate.CannotBePlanned(..))
        | Error(Nil) -> False
      }
    })
  assert by_an_item == []
    as "no item's cast destroys the creature it is used on"
}
