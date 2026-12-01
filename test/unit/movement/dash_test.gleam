//// The dash's rows and rule (`genesis_prime/unit/movement/dash`): the Spell4 each direction of 0x015C
//// and of 0x00DE names, what each costs, and that both messages are paid by one rule. Expected values come from the client's rows
//// (`gleam run -m tools/table_rows -- GameFormula 477 478 479 480` and
//// `-- Spell4 28770 28771 28772 28773`) and from the client's own code, which maps the
//// direction to the GameFormula row (`0x14039f590`: 1 Forward, 2 Backward, 3 Left, 4 Right).

import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/platform/socket/client_refusal.{Unwritten}
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/dash
import gleam/list
import support/fixture_tables
import tools/owned_test
import unit/cast/class_resource_support

pub fn each_dash_direction_names_one_dash_spell_and_each_costs_100_of_type_16_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let dashes = dash.dashes(tables:)
  // Direction, its GameFormula row (dataint0 is the Spell4 id), the Spell4 and its
  // description: innateCostType0 16 and innateCost0 100 on each.
  [
    #(1, 479, 28_772, "Dash Forward (Knockdown) - Tier 1"),
    #(2, 480, 28_773, "Dash Backward (Knockdown) - Tier 1"),
    #(3, 477, 28_770, "Dash Left (Knockdown) - Tier 1"),
    #(4, 478, 28_771, "Dash Right (Knockdown) - Tier 1"),
  ]
  |> list.each(fn(row) {
    let #(direction, formula, spell4_id, _description) = row
    let assert Ok(formula_row) =
      game_formula.get(tables:, id: GameFormulaId(formula))
      as "the dash's GameFormula row is in the fixture"
    assert formula_row.dataint0 == spell4_id
      as "the rows as the client's table holds them (table_rows -- GameFormula 477 478 479 480)"
    assert dash.spell4_id_of(dashes:, kind: intent_unit.Knockdown, direction:)
      == Ok(spell4_id)
      as "the direction's GameFormula row names its Spell4 in dataint0"
    assert dash.costs_of(dashes:, kind: intent_unit.Knockdown, direction:)
      == Ok([
        spell_plan.SlotCost(
          slot: class_resource.dash_slot,
          amount: 100,
          result: 177,
        ),
      ])
      as "innateCostType0 16 reads resource slot 7 (stat 9) and refuses with 177; innateCost0 is 100"
  })
  list.each([0, 5, 7], fn(direction) {
    assert dash.spell4_id_of(dashes:, kind: intent_unit.Knockdown, direction:)
      == Error(Nil)
      as "the client sends no other direction (0x14039f590 maps only 1 to 4)"
    assert dash.costs_of(dashes:, kind: intent_unit.Knockdown, direction:)
      == Error(Nil)
  })
}

fn dash_cost() -> List(spell_plan.Cost) {
  [
    spell_plan.SlotCost(
      slot: class_resource.dash_slot,
      amount: 100,
      result: 177,
    ),
  ]
}

pub fn each_dash_press_direction_names_the_spell_of_its_game_formula_row_and_each_costs_100_of_type_16_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let dashes = dash.dashes(tables:)
  // Direction, its GameFormula row (dataint0 the Spell4 on foot, dataint01 the Spell4 in a
  // spaceship): `0x14039ef50` maps 1 to 421, 2 to 422, 3 to 419 and 4 to 420.
  [
    #(1, 421, 25_295, 45_650),
    #(2, 422, 25_296, 45_651),
    #(3, 419, 25_293, 45_648),
    #(4, 420, 25_294, 45_649),
  ]
  |> list.each(fn(row) {
    let #(direction, formula, on_foot, spaceship) = row
    let assert Ok(formula_row) =
      game_formula.get(tables:, id: GameFormulaId(formula))
      as "the press's GameFormula row is in the fixture"
    assert formula_row.dataint0 == on_foot && formula_row.dataint01 == spaceship
      as "the rows as the client's table holds them (table_rows -- GameFormula 419 420 421 422)"
    assert dash.spell4_id_of(dashes:, kind: intent_unit.Press, direction:)
      == Ok(on_foot)
      as "the direction's GameFormula row names its Spell4 in dataint0, not the knockdown's 477 to 480"
    assert dash.costs_of(dashes:, kind: intent_unit.Press, direction:)
      == Ok(dash_cost())
      as "innateCostType0 16 reads resource slot 7 (stat 9) and refuses with 177; innateCost0 is 100"
    let assert Ok(spaceship_row) = spell4.get(tables:, id: Spell4Id(spaceship))
      as "the spaceship spell is in the fixture"
    assert spell_plan.innate_costs(row: spaceship_row) == Ok(dash_cost())
      as "the spaceship spell (dataint01) costs the same: Spell4 45648 to 45651"
  })
}

pub fn a_dash_press_direction_the_client_never_sends_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let dashes = dash.dashes(tables: fixture_tables.shared())
  use direction <- list.each([0, 5, 6, 7])
  assert dash.costs_of(dashes:, kind: intent_unit.Press, direction:)
    == Error(Nil)
    as "0x14039ef50 gives no spell for any other direction"
  assert dash.take(
      dashes:,
      kind: intent_unit.Press,
      life: player_life.Alive,
      resources: class_resource_support.resources_of(1),
      direction:,
    )
    == Error(
      dash.UnknownDirection(Unwritten(
        message_id: 0x00DE,
        field: "the direction",
        value: direction,
      )),
    )
    as "0x14039eff0 sends only after a spell is found, so the connection ends"
}

/// What both messages ask for, from a player of this life holding this much dash energy
/// (the property 38 maximum, which a new player enters at): one `take` for each message.
fn taken_by_both(
  life life: player_life.State,
  energy energy: Float,
) -> #(Result(dash.Taken, dash.Refusal), Result(dash.Taken, dash.Refusal)) {
  let dashes = dash.dashes(tables: fixture_tables.shared())
  let resources =
    class_resource_support.resources_with(
      class_id: 1,
      changes: [#(38, energy)],
      level: 1,
    )
  let take = fn(kind) {
    dash.take(dashes:, kind:, life:, resources:, direction: 2)
  }
  #(take(intent_unit.Press), take(intent_unit.Knockdown))
}

pub fn a_dash_press_and_a_knockdown_dash_pay_the_same_from_the_same_energy_test() -> Nil {
  use <- owned_test.run(10_000)
  // The energy held, and whether the cost of 100 is met: the client's check cuts the
  // float to a whole number before it compares (opcode.0x15c, CheckInnateCost).
  [
    #(200.0, True),
    #(100.9, True),
    #(100.0, True),
    #(99.9, False),
    #(0.0, False),
  ]
  |> list.each(fn(row) {
    let #(energy, met) = row
    let expected = case met {
      True ->
        Ok(
          dash.Pays(payments: [
            class_resource.Payment(slot: class_resource.dash_slot, amount: 100),
          ]),
        )
      False -> Ok(dash.Dropped(reason: dash.EnergyBelowCost(result: 177)))
    }
    let #(press, knockdown) = taken_by_both(life: player_life.Alive, energy:)
    assert press == expected
      as "opcode.0xde: the press costs 100 of slot 7, result 177 from a whole-number cut"
    assert knockdown == press
      as "opcode.0xde and opcode.0x15c: one rule, one meter, the same cost"
  })
}

pub fn a_dash_press_by_a_dead_player_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(press, knockdown) = taken_by_both(life: player_life.Dead, energy: 200.0)
  assert press == Ok(dash.Dropped(reason: dash.PlayerDead))
    as "Spell4Conditions 1 bit 0: a dead player's press check gives 57"
  assert knockdown == press
}
