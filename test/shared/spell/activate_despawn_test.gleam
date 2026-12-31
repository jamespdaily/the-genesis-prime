//// The DespawnUnit rows of the activate spells (genesis_prime/shared/spell/activate): a row
//// that reaches the unit the player used is read as that unit's removal, with its delay, and
//// a row with a column no code of the client reads is left out with that column named.
//// Expected values come from the client's Spell4Effects table.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/activate.{
  type Planned, type UsedUnitDespawn, Planned, UsedUnitDespawn,
}
import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/coverage/effect_row
import tools/owned_test
import unitest

/// A DespawnUnit row (type 97) added beside the Activate row 2821 of Spell4 1817 (targetFlags
/// 2, the primary target), with the cells named replaced; the body gets the row's read and the
/// plan of the spell.
fn despawn_row_added(
  with cells: List(#(String, planted_table.Cell)),
  body body: fn(Result(UsedUnitDespawn, activate.LeftOut), Result(Planned, Nil)) ->
    Nil,
) -> Nil {
  fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 2821,
    id: 99_097,
    with: [#("effectType", Integer(97)), ..cells],
    body: fn(tables) {
      let assert Ok(row) =
        spell4_effects.get(tables:, id: Spell4EffectsId(99_097))
      body(
        activate.despawn_reading(effect: row),
        activate.planned_of(
          activations: activate.activations(tables:),
          spell4_id: 1817,
        ),
      )
    },
  )
}

pub fn an_activate_spell_despawn_row_past_the_caster_is_read_with_its_delay_test() -> Nil {
  use <- owned_test.run(60_000)
  // The row is aimed at the primary target (targetFlags 2) with a delay of 900 ms and holds
  // no dataBits and no prerequisite, as the despawn row of Spell4 49908 (the spell of the
  // quest creature Creature2 45535) does.
  use <- unitest.guard(client_tables.present())
  use reading, planned <- despawn_row_added(with: [#("delayTime", Integer(900))])
  assert reading
    == Ok(UsedUnitDespawn(
      Spell4EffectsId(99_097),
      delay_ms: 900,
      end: activate.Leaves,
    ))
    as "the row is read as the used unit's removal after its delay"
  let assert Ok(Planned(despawns:, dropped:, ..)) = planned
    as "Spell4 1817 is planned"
  assert despawns
    == [
      UsedUnitDespawn(
        Spell4EffectsId(99_097),
        delay_ms: 900,
        end: activate.Leaves,
      ),
    ]
    as "the spell's plan holds the removal for the cast to tell"
  assert dropped.despawns == []
    as "and the row is not among the rows the cast leaves out"
}

pub fn an_activate_spell_despawn_row_with_no_delay_leaves_at_the_go_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  use reading, planned <- despawn_row_added(with: [#("delayTime", Integer(0))])
  assert reading
    == Ok(UsedUnitDespawn(
      Spell4EffectsId(99_097),
      delay_ms: 0,
      end: activate.Leaves,
    ))
    as "a row of delayTime 0 removes the unit at the go"
  let assert Ok(Planned(despawns:, ..)) = planned as "Spell4 1817 is planned"
  assert list.map(despawns, fn(row) { row.delay_ms }) == [0]
}

pub fn an_activate_spell_despawn_row_with_data_bits_stays_left_out_with_its_column_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 97774 holds dataBits00 247248, 76671 holds dataBits00 2 and 70045 holds
  // dataBits01 5; no code of the client reads either column of the type.
  use <- unitest.guard(client_tables.present())
  list.each(
    [
      #("dataBits00", 247_248, "dataBits00"),
      #("dataBits00", 2, "dataBits00"),
      #("dataBits01", 5, "dataBits01"),
    ],
    fn(planted) {
      let #(column, value, named) = planted
      use reading, planned <- despawn_row_added(with: [
        #(column, Integer(value)),
      ])
      let assert Error(left_out) = reading
        as { column <> " " <> int.to_string(value) <> " is left out" }
      assert left_out.effect_id == Spell4EffectsId(99_097)
      assert string.contains(left_out.why, named)
        && string.contains(left_out.why, int.to_string(value))
        as "the reason names the column and its value"
      let assert Ok(Planned(despawns:, dropped:, ..)) = planned
        as "the spell is still planned"
      assert despawns == []
      assert dropped.despawns == [left_out]
        as "the row is among the rows the cast leaves out, once"
    },
  )
}

pub fn an_activate_spell_despawn_row_with_a_prerequisite_stays_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  // None of the rows of the tables with no dataBits holds a prerequisite, so the cases
  // are planted with Prerequisite 20210, a row of the tables: the activate cast checks no
  // apply prerequisite of the row.
  use <- unitest.guard(client_tables.present())
  list.each(
    ["prerequisiteIdCasterApply", "prerequisiteIdTargetApply"],
    fn(column) {
      use reading, planned <- despawn_row_added(with: [
        #(column, Integer(20_210)),
      ])
      let assert Error(left_out) = reading as { column <> " 20210 is left out" }
      assert string.contains(left_out.why, "prerequisite")
        as "the reason names the prerequisite"
      let assert Ok(Planned(despawns:, dropped:, ..)) = planned
        as "the spell is still planned"
      assert despawns == []
      assert dropped.despawns == [left_out]
    },
  )
}

pub fn a_despawn_row_aimed_at_the_caster_alone_stays_left_out_with_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  // A row of targetFlags 1 removes the caster's own unit, which a cast of the caster's
  // process decides, not the used unit's removal; the spell's plan names the reason.
  use <- unitest.guard(client_tables.present())
  use reading, planned <- despawn_row_added(with: [
    #("targetFlags", Integer(1)),
  ])
  let assert Error(left_out) = reading
    as "a caster-only row is not the used unit's removal"
  assert string.contains(left_out.why, "caster")
    as "the reason names the caster"
  let assert Ok(Planned(despawns:, dropped:, ..)) = planned
    as "the spell is planned"
  assert despawns == [] as "the used unit is not removed by it"
  assert dropped.despawns == []
    as "and it is not counted among the rows aimed past the caster"
}

pub fn every_despawn_row_past_the_caster_in_an_activate_set_is_read_or_left_out_with_a_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let activated = activate.activated_spell_ids(tables:, sources:)
  let rows =
    list.filter(spell4_effects.all(tables), fn(row) {
      row.effect_type == 97
      && activate.despawns_past_caster(effect: row)
      && !spell_plan.is_child(sources:, spell4_id: row.spell_id)
      && set.contains(activated, row.spell_id)
    })
  let #(read, left_out) =
    list.partition(rows, fn(row) {
      result.is_ok(activate.despawn_reading(effect: row))
    })
  assert list.all(left_out, fn(row) {
    row.data_bits00 != 0 || row.data_bits01 != 0
  })
    as "a row past the caster is left out only for a dataBits column"
  assert list.all(read, fn(row) { row.data_bits00 == 0 && row.data_bits01 == 0 })
    as "a row with no dataBits is read"
  assert list.length(read) == 214
    as "table_rows -- Spell4Effects effectType=97: 214 of the 217 despawn rows past the caster in a spell the activate cast names, and no Proxy or Proc names as its child, hold no dataBits and no prerequisite"
  assert list.length(left_out) == 3
    as "table_rows -- Spell4Effects effectType=97: 217 despawn rows past the caster sit in such a spell, so 3 hold a dataBits00 or dataBits01, which no code of the client reads"
}

pub fn no_caster_only_despawn_row_sits_in_an_activate_set_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let activated = activate.activated_spell_ids(tables:, sources:)
  let in_sets =
    list.filter(spell4_effects.all(tables), fn(row) {
      row.effect_type == 97 && set.contains(activated, row.spell_id)
    })
  let #(caster_only, past) =
    list.partition(in_sets, fn(row) {
      !activate.despawns_past_caster(effect: row)
    })
  assert caster_only == []
    as "table_rows -- Spell4Effects effectType=97 targetFlags=1: no caster-only row sits in a spell the activate cast names, so the cast has no caster-only row to read"
  let #(read, left_out) =
    list.partition(past, fn(row) {
      result.is_ok(activate.despawn_reading(effect: row))
    })
  assert list.length(read) == 218 && list.length(left_out) == 3
    as "and the 221 rows past the caster are 218 read and 3 left out for a dataBits column"
}

pub fn a_despawn_row_of_a_spell_only_an_item_casts_with_no_activate_row_is_left_out_with_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 24501 is an item's spell (ItemSpecial.spell4IdOnActivate) that holds Spell4Effects
  // 89875, a DespawnUnit row of targetFlags 2 and delayTime 6000, and a QuestAdvanceObjective
  // row, with no Activate row; no Creature2 activate column names it. An item's cast of a
  // spell with no Activate row is no use of its target (`cast.makes_a_use`), so the cast
  // tells no removal of it, and the plan leaves the row out with that reason.
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let named_by_a_creature =
    list.any(creature2.all(tables), fn(row) {
      list.any(activate.creature_of(row:).columns, fn(column) {
        column.spell4_id == 24_501
      })
    })
  assert !named_by_a_creature
    as "no Creature2 activate column names Spell4 24501"
  let assert Ok(Planned(effects:, despawns:, dropped:, ..)) =
    activate.planned_of(
      activations: activate.activations(tables:),
      spell4_id: 24_501,
    )
    as "Spell4 24501 is planned"
  assert effects == [] as "the spell holds no Activate row"
  assert despawns == [] as "no removal is read from it"
  let assert [left_out] = dropped.despawns
    as "its despawn row is left out, once"
  assert left_out.effect_id == Spell4EffectsId(89_875)
  assert string.contains(left_out.why, "item")
    && string.contains(left_out.why, "no use")
    as "the reason says an item's cast of the spell is no use of a creature"
}

pub fn every_despawn_row_the_activate_cast_reads_sits_in_a_spell_with_an_activate_row_or_one_a_creature_names_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let activations = activate.activations(tables:)
  let named =
    list.flat_map(creature2.all(tables), fn(row) {
      list.map(activate.creature_of(row:).columns, fn(column) {
        column.spell4_id
      })
    })
    |> set.from_list
  let strays =
    list.filter_map(
      set.to_list(activate.activated_spell_ids(
        tables:,
        sources: spell_plan.sources_of(tables:),
      )),
      fn(spell4_id) {
        case activate.planned_of(activations:, spell4_id:) {
          Ok(Planned(effects: [], despawns: [_, ..], ..)) ->
            case set.contains(named, spell4_id) {
              True -> Error(Nil)
              False -> Ok(spell4_id)
            }
          _ -> Error(Nil)
        }
      },
    )
  assert strays == []
    as "a spell only an item casts, with no Activate row, reads no removal: the item's cast is no use of a unit"
}

pub fn a_despawn_row_in_a_spell_the_activate_cast_cannot_plan_is_counted_unread_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let activated = activate.activated_spell_ids(tables:, sources:)
  let activations = activate.activations(tables:)
  let in_sets =
    list.filter(spell4_effects.all(tables), fn(row) {
      row.effect_type == 97
      && activate.despawns_past_caster(effect: row)
      && result.is_ok(activate.despawn_reading(effect: row))
      && !spell_plan.is_child(sources:, spell4_id: row.spell_id)
      && set.contains(activated, row.spell_id)
    })
  let #(plannable, refused) =
    list.partition(in_sets, fn(row) {
      activate.reads_despawn(activations:, effect: row)
    })
  assert list.length(refused) == 7
    as "table_rows -- Spell4Effects effectType=97: 7 of the 214 rows that despawn_reading accepts, in a spell the activate cast names and no Proxy or Proc names as its child, sit in a spell the plan refuses (6) or reads no removal from (1, Spell4Effects 89875). Seven rows of spells a Fluff or Scale row on the used unit no longer refuses are read: 97422, 106526, 112174, 146552, 163680, 180932 and 189847; and four of spells whose other rows aimed at the used unit are left out and named: 98581, 112328, 163634 and 197490"
  assert list.length(plannable) == 207 as "the 207 left can reach a go"
  assert effect_row.unread_by_type(tables:, effects: refused)
    == dict.from_list([#(97, 7)])
    as "none of the 7 is counted read"
}
