//// The bonuses of the picked crafting talents (`genesis_prime/shared/tradeskill/talent_bonus`)
//// and what they make of a circuit craft's arithmetic. Expected values come from these places.
//// - `0x14079e410` and `0x1405e6300`: an entry counts when each asked filter that is not 0
////   equals the entry's or the entry's is 0; the sum plus 0.00001 is cut to a whole number.
//// - `0x14079e7c0`: a flag kind holds when an entry matches the tradeskill and the item type.
//// - `0x1405a3e60`, `0x1405918a0`, `0x140591e40` and `0x140591d80`: what kinds 1, 2, 3, 8, 9
////   and 21 change; `0x1405917b0`: the split byte is the step over the steps, times 255, plus
////   0.5, cut.
//// - TradeskillBonus and TradeskillTalentTier rows (the fixture), by `tools/table_rows`.
////   Weaponsmith (1): 303 is kind 1 of 5, 307 kind 2 of 12.5, 309 kind 3 of 1, 304 kind 8 of
////   10, 306 kind 9 of 1, 308 kind 21 of 1, 305 kind 6 of 1 for the material item types 521
////   and 540, 310 kind 12 with the element 4 (Fire), 359 kinds 8 and 13. Technologist (16): 268
////   is kind 6 of 4 for the output item type 214 and the material item type 202.
//// - Recipe 5617 makes Item2 81404 (item type 51), of two sockets of share 0.5. With core 84107
////   one click of charge is a chance of 0.15625 and one wrong element 0.625
////   (`circuit_craft_test`).

import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/character/tradeskill/talents
import genesis_prime/data/message/tradeskill_circuit_finish.{
  TradeskillCircuitFinish,
}
import genesis_prime/data/table/id.{TradeskillBonusId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_bonus
import genesis_prime/data/table/tradeskill_talent_tier
import genesis_prime/platform/store/store.{HeldTalent}
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/tradeskill/talent_bonus
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import support/character_tables
import support/fixture_tables
import tools/owned_test
import unitest

const weaponsmith = 1

const armorer = 12

const outfitter = 14

const technologist = 16

/// The item type of recipe 5617's output, Item2 81404.
const weapon_type = 51

const output_item = 81_404

const weak_core = 84_107

/// Air on entry 0 and Fire on entry 1: 1 + 4 x 8.
const air_fire = 33

/// Air on both entries.
const air_air = 9

/// The bonuses of `picks`, each a tradeskill, a tier index and a TradeskillBonus id.
fn bonuses(picks picks: List(#(Int, Int, Int))) -> talent_bonus.Bonuses {
  talent_bonus.of(
    picks: list.map(picks, fn(pick) { HeldTalent(pick.0, pick.1, pick.2) }),
    tables: character_tables.shared(),
  )
}

pub fn bonuses_add_up_as_the_client_adds_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let highest = fn(picks, tradeskill_id) {
    talent_bonus.sum(
      bonuses: bonuses(picks:),
      amount: talent_bonus.HighestChanceAdded,
      tradeskill_id:,
      output_type_id: weapon_type,
      material_type_id: 0,
    )
  }
  assert highest([], weaponsmith) == 0 as "no pick"
  assert highest([#(1, 3, 307)], weaponsmith) == 12 as "12.5 is cut to 12"
  assert highest([#(1, 3, 307), #(1, 6, 307)], weaponsmith) == 25
    as "the same bonus on two tiers counts twice, and two of 12.5 give 25"
  assert highest([#(1, 3, 307)], armorer) == 0 as "another tradeskill"
  let tailored = [#(16, 5, 268)]
  let armed = [#(1, 2, 305)]
  let rows = [
    #("the output and the material", tailored, technologist, 214, 202, 4),
    #("another output item type", tailored, technologist, 361, 202, 0),
    #("another material item type", tailored, technologist, 214, 391, 0),
    #("another tradeskill", tailored, weaponsmith, 214, 202, 0),
    #("an entry for any output", armed, weaponsmith, weapon_type, 521, 1),
    #("its other material type", armed, weaponsmith, weapon_type, 540, 1),
    #("a material it does not name", armed, weaponsmith, weapon_type, 197, 0),
    #("a material of 0 asks every entry", armed, weaponsmith, weapon_type, 0, 2),
    #(
      "two tiers of it",
      [#(1, 2, 305), #(1, 5, 305)],
      weaponsmith,
      weapon_type,
      521,
      2,
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, picks, tradeskill_id, output_type_id, material_type_id, saved) =
      row
    assert talent_bonus.sum(
        bonuses: bonuses(picks:),
        amount: talent_bonus.MaterialSaved,
        tradeskill_id:,
        output_type_id:,
        material_type_id:,
      )
      == saved
      as why
  })
}

pub fn a_flag_bonus_holds_only_when_picked_test() -> Nil {
  use <- owned_test.run(60_000)
  let blocked = talent_bonus.ElementBlocked
  let mark = talent_bonus.MakersMark
  let fire = 4
  let water = 2
  let rows = [
    #("no element with no pick", [], blocked, weaponsmith, fire, False),
    #("no mark with no pick", [], mark, weaponsmith, weapon_type, False),
    #("the element", [#(1, 2, 310)], blocked, weaponsmith, fire, True),
    #("another element", [#(1, 2, 310)], blocked, weaponsmith, water, False),
    #("the mark", [#(1, 0, 359)], mark, weaponsmith, weapon_type, True),
    #("the element elsewhere", [#(1, 2, 310)], blocked, armorer, fire, False),
    #("the mark elsewhere", [#(1, 0, 359)], mark, armorer, weapon_type, False),
  ]
  list.each(rows, fn(row) {
    let #(why, picks, flag, tradeskill_id, output_type_id, held) = row
    assert talent_bonus.held(
        bonuses: bonuses(picks:),
        flag:,
        tradeskill_id:,
        second: output_type_id,
      )
      == held
      as why
  })
}

/// A bonus one tier offers: the tier's tradeskill and row, and the bonus's row.
type Choice {
  Choice(
    tradeskill_id: Int,
    tier_id: Int,
    bonus: tradeskill_bonus.TradeskillBonus,
  )
}

/// Every choice of the tiers of the tradeskills the Tradeskill table holds.
fn choices() -> List(Choice) {
  let tables = character_tables.shared()
  let tradeskills = list.map(tradeskill.all(tables), fn(row) { row.id })
  list.flat_map(tradeskill_talent_tier.all(tables), fn(tier) {
    case list.contains(tradeskills, tier.trade_skill_id) {
      False -> []
      True ->
        [
          tier.trade_skill_bonus_id00,
          tier.trade_skill_bonus_id01,
          tier.trade_skill_bonus_id02,
          tier.trade_skill_bonus_id03,
          tier.trade_skill_bonus_id04,
        ]
        |> list.filter(fn(bonus_id) { bonus_id != 0 })
        |> list.map(fn(bonus_id) {
          let assert Ok(bonus) =
            tradeskill_bonus.get(tables:, id: TradeskillBonusId(bonus_id))
            as "a tier's bonus has its row"
          Choice(tradeskill_id: tier.trade_skill_id, tier_id: tier.id, bonus:)
        })
    }
  })
}

/// The kind and the first filter of each of the row's slots that hold a kind.
fn slots(bonus: tradeskill_bonus.TradeskillBonus) -> List(#(Int, Int)) {
  [
    #(bonus.tradeskill_bonus_enum00, bonus.object_id_primary00),
    #(bonus.tradeskill_bonus_enum01, bonus.object_id_primary01),
    #(bonus.tradeskill_bonus_enum02, bonus.object_id_primary02),
  ]
  |> list.filter(fn(slot) { slot.0 != 0 })
}

/// What the server does of a choice.
type Done {
  Works
  Half
  Gap
}

fn done(choice: Choice) -> Done {
  let kinds = list.map(slots(choice.bonus), fn(slot) { slot.0 })
  let applied = list.count(kinds, talent_bonus.applied)
  case applied, list.length(kinds) - applied {
    0, _ -> Gap
    _, 0 -> Works
    _, _ -> Half
  }
}

pub fn every_bonus_a_tier_offers_has_a_rule_or_a_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  let offered = choices()
  let counted = fn(kind) {
    let of_kind = list.filter(offered, fn(choice) { done(choice) == kind })
    #(
      list.length(of_kind),
      of_kind
        |> list.map(fn(choice) { choice.bonus.id })
        |> list.unique
        |> list.length,
    )
  }
  assert list.length(offered) == 176 as "176 choices"
  assert #(counted(Works), counted(Half), counted(Gap))
    == #(#(126, 70), #(5, 5), #(45, 45))
    as "choices and distinct rows that work, half work and are a gap"
  let unapplied =
    offered
    |> list.flat_map(fn(choice) { slots(choice.bonus) })
    |> list.map(fn(slot) { slot.0 })
    |> list.filter(fn(kind) { !talent_bonus.applied(kind) })
    |> list.unique
    |> list.sort(int.compare)
  assert unapplied == list.map(talent_bonus.unbuilt_kinds, fn(kind) { kind.0 })
    as "every kind with no rule is one the gap is written from"
  let no_kind =
    offered
    |> list.filter(fn(choice) { slots(choice.bonus) == [] })
    |> list.map(fn(choice) { choice.bonus.id })
  assert no_kind == [153] as "one choice holds no kind, the talent Gatherer"
  // One pick in a tier, so the elements a character can block are the tiers that offer one.
  list.each(
    list.unique(list.map(offered, fn(choice) { choice.tradeskill_id })),
    fn(tradeskill_id) {
      let tiers =
        offered
        |> list.filter(fn(choice) {
          choice.tradeskill_id == tradeskill_id
          && list.any(slots(choice.bonus), fn(slot) { slot.0 == 12 })
        })
        |> list.map(fn(choice) { choice.tier_id })
        |> list.unique
      assert list.length(tiers) <= 3
        as {
          "at most three elements blocked in " <> int.to_string(tradeskill_id)
        }
    },
  )
}

pub fn a_gap_names_the_talent_that_holds_no_kind_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  assert list.any(talents.gaps(), fn(entry) {
    string.contains(entry.missing, "TradeskillBonus 153")
  })
    as "Gatherer, the one choice with no kind"
}

pub fn a_tier_bonus_with_no_row_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "TradeskillBonus",
      id: 303,
    )
    as "the fixture holds TradeskillBonus 303, of a Weaponsmith tier"
  assert fixture_tables.load(rows:)
    == Error(table_store.RowMissing(
      from_table: "TradeskillTalentTier",
      column: "tradeSkillBonusId00 to tradeSkillBonusId04",
      to_table: "TradeskillBonus",
      id: 303,
    ))
    as "a tier that offers a bonus with no row fails the load"
}

pub fn only_two_bonus_rows_name_another_tradeskill_than_their_tier_test() -> Nil {
  use <- owned_test.run(60_000)
  let others =
    choices()
    |> list.filter(fn(choice) {
      list.any(slots(choice.bonus), fn(slot) { slot.1 != choice.tradeskill_id })
    })
    |> list.map(fn(choice) { choice.bonus.id })
    |> list.unique
    |> list.sort(int.compare)
  assert others == [329, 331] as "the two rows"
  // Each counts for the tradeskill it is picked in, as its tooltip says (marked guess).
  let cut = fn(tradeskill_id) {
    talent_bonus.sum(
      bonuses: bonuses(picks: [#(armorer, 0, 329)]),
      amount: talent_bonus.MismatchCut,
      tradeskill_id:,
      output_type_id: 0,
      material_type_id: 0,
    )
  }
  assert #(cut(armorer), cut(outfitter)) == #(5, 0) as "329, an Armorer tier's"
  let saved = fn(tradeskill_id) {
    talent_bonus.sum(
      bonuses: bonuses(picks: [#(outfitter, 2, 331)]),
      amount: talent_bonus.MaterialSaved,
      tradeskill_id:,
      output_type_id: 0,
      material_type_id: 540,
    )
  }
  assert #(saved(outfitter), saved(weaponsmith)) == #(1, 0)
    as "331, an Outfitter tier's"
}

/// The figures of a Weaponsmith's craft of its weapon with these picks.
fn talented(picks picks: List(Int)) -> circuit.Values {
  circuit.values(
    tables: character_tables.shared(),
    bonuses: bonuses(
      picks: list.index_map(picks, fn(bonus_id, tier) {
        #(weaponsmith, tier, bonus_id)
      }),
    ),
    tradeskill_id: weaponsmith,
    output_type_id: weapon_type,
  )
}

/// What the finish window of recipe 5617 shows with these picks.
fn shown(
  picks picks: List(Int),
  charges charges: List(Int),
  groups groups: Int,
  split split_step: Int,
) -> Result(circuit_craft.Figures, circuit_craft.Refusal) {
  circuit_craft.figures(
    tables: character_tables.shared(),
    output_item2_id: output_item,
    press: TradeskillCircuitFinish(
      client_cast_id: 7,
      station_unit_id: 40,
      schematic_id: 5617,
      property_word: 0x0100000000002321,
      core_item2_id: weak_core,
      split_step:,
      charges: list.map(charges, int.bitwise_and(_, 0xFFFF_FFFF)),
    ),
    socket_groups: groups,
    entitlements: dict.new(),
    values: talented(picks:),
  )
}

pub fn a_talent_changes_the_circuit_arithmetic_test() -> Nil {
  use <- owned_test.run(60_000)
  let still = [0, 0, 0, 0, 0]
  let one = [1, 0, 0, 0, 0]
  let two = [2, 0, 0, 0, 0]
  let rows = [
    #("no talent, one wrong element", [], still, air_air, 0.625, 0.3),
    #("kind 1", [303], still, air_air, 0.5, 0.3),
    #("kind 1 twice", [303, 303], still, air_air, 0.375, 0.3),
    #(
      "kind 1 five times, at its least",
      list.repeat(303, 5),
      still,
      air_air,
      0.125,
      0.3,
    ),
    #("kind 2", [307], one, air_fire, 0.15625, 0.42),
    #("kind 2 twice", [307, 307], one, air_fire, 0.15625, 0.55),
    #("kind 8", [304], one, air_fire, 0.140625, 0.27),
    #("kinds 2 and 8", [307, 304], one, air_fire, 0.140625, 0.378),
    #("kind 9: one click is half", [306], one, air_fire, 0.078125, 0.3),
    #("kind 9: two clicks are one", [306], two, air_fire, 0.15625, 0.3),
  ]
  list.each(rows, fn(row) {
    let #(why, picks, charges, groups, chance, highest) = row
    let assert Ok(figures) = shown(picks:, charges:, groups:, split: 0) as why
    assert float.loosely_equals(
      figures.chance,
      with: chance,
      tolerating: 0.00001,
    )
      as why
    assert float.loosely_equals(
      figures.highest,
      with: highest,
      tolerating: 0.00001,
    )
      as why
  })
  // Kind 3: the limit of 128 takes four clicks of 32, one pick's 160 five.
  let five = [5, 0, 0, 0, 0]
  let six = [6, 0, 0, 0, 0]
  assert shown(picks: [], charges: five, groups: air_fire, split: 0)
    == Error(circuit_craft.Charge(5))
  let assert Ok(_) =
    shown(picks: [309], charges: five, groups: air_fire, split: 0)
    as "one kind 3 takes a fifth click"
  assert shown(picks: [309], charges: six, groups: air_fire, split: 0)
    == Error(circuit_craft.Charge(6))
  assert talented(picks: list.repeat(309, 20)).charge_limit == 512
    as "the limit stops at 512"
  assert talented(picks: list.repeat(306, 6)).charge_step == 1
    as "a click is at least 1"
  // Kind 21: 2 to the power of the picks steps.
  let bytes = fn(picks, steps) {
    list.map(steps, circuit.split_byte(values: talented(picks:), step: _))
  }
  assert bytes([], [0, 1]) == [0, 255] as "no talent"
  assert bytes([308], [0, 1, 2]) == [0, 128, 255] as "two steps"
  assert bytes([308, 308], [1, 2, 3, 4]) == [64, 128, 191, 255] as "four steps"
  assert shown(picks: [308], charges: still, groups: air_fire, split: 3)
    == Error(circuit_craft.Split(3))
  let assert Ok(_) =
    shown(picks: [308], charges: still, groups: air_fire, split: 2)
    as "a second step with kind 21"
  Nil
}
