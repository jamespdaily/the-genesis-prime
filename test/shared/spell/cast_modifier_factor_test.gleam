//// A property modifier row that holds a factor (`genesis_prime/unit/cast/cast`, a go of a
//// `spell_plan.PropertyModifier` whose `factor` is set). Expected values come from these places.
//// - `Spell4Effects.effectType.11.change` and ComputeEffectValue `0x140565600`: the amount a
////   stat modifier shows is its parameters' stat part (rounded to a whole number) plus their
////   flat part; the server adds it to the row's own flat amount (a marked guess: the client
////   never applies a type 11 row itself, so how the amount joins the row's x is open).
//// - The amount is worked out at the go from the caster as it stood before the go's own
////   effects, as an absorb pool and a heal's amount are (`cast_heal.healed_on`); the server
////   holds it as a 32-bit float without rounding it or clamping it (the server's choice).
//// - `PassedInValueAtLevel` `0x1404de840`: a type 18 parameter reads the passed-in value times
////   the row's property's valuePerPoint. A spell cast from an item hands down the item's
////   passed-in value (6.5 at the item's power level 5, GameFormula 991: 5.0 + 0.3 x 5), the
////   caster's own is 5.3 at level 1; reading an item's power level here is a marked guess.
//// - A level-1 Novice's Support Rating is 55.6875, so its Support Power is 13.921875
////   (`attacker_support`), and a Support Rating of 1600.0 is a Support Power of 400.
//// The ally is unit 40, in connection 2's stay 2; the caster is the default caster's unit 7.

import connection/intent_support
import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id, UnitProperty2Id}
import genesis_prime/shared/combat/damage.{
  type ModifierFactor, Formula, ModifierFactor, Parameter,
}
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/lasting.{LastingRow}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spend
import genesis_prime/shared/unit/unit_properties.{Change}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/sight/player_address.{
  type PlayerAddress, PlayerAddress,
}
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/attacker_support
import support/player_state_support
import support/properties_support
import tools/owned_test
import unit/cast/cast_support as support

const ally = 40

const bag_of_base_3 = 11

/// The flat amount of a change.
fn flat_of(modifier: unit_properties.Modifier) -> Float {
  let assert Change(flat:, ..) = modifier as "the row's modifier is a change"
  flat
}

/// The planted row of the caster's own spell: a change of BaseCritChance (property 102, base
/// 0.0), multiplier 1.0 and flat 0.0, holding the factor, for 8000 ms.
fn own_row(
  id id: Int,
  factor factor: option.Option(ModifierFactor),
) -> spell_plan.PropertyModifier {
  spell_plan.PropertyModifier(
    effect_id: Spell4EffectsId(id),
    phase_flags: -1,
    change: spell_plan.PropertyChange(Change(
      property: UnitProperty2Id(102),
      mode: 3,
      multiplier: 1.0,
      flat: 0.0,
      per_level: 0.0,
    )),
    row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 8000)),
    condition: spell_plan.Always,
    tag: spend.always,
    armor: None,
    factor:,
  )
}

/// A factor of these parameters (the four slots, the rest empty) over a property whose
/// valuePerPoint is `value_per_point`.
fn factor_of(
  parameters parameters: List(#(Int, Float)),
  value_per_point value_per_point: Float,
) -> ModifierFactor {
  let slots =
    list.append(
      list.map(parameters, fn(parameter) { Parameter(parameter.0, parameter.1) }),
      [
        Parameter(0, 0.0),
        Parameter(0, 0.0),
        Parameter(0, 0.0),
        Parameter(0, 0.0),
      ],
    )
  ModifierFactor(
    formula: Formula(
      multiplier: 1.0,
      base: 0.0,
      parameters: list.take(slots, 4),
    ),
    value_per_point:,
  )
}

/// The Novice Esper (support power 13.921875, level 1) as the caster.
fn novice() -> Caster {
  cast_state.Caster(..support.caster(), stats: attacker_support.novice())
}

pub fn a_go_adds_the_factor_amount_to_the_casters_property_test() -> Nil {
  use <- owned_test.run(10_000)
  // Parameters 13 with 0.5 and 10 with 1.5: whole(0.5 x 13.921875) + 1.5 x 1 = 7 + 1.5.
  let factor =
    factor_of(parameters: [#(13, 0.5), #(10, 1.5)], value_per_point: 0.0)
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [
        own_row(id: 135_954, factor: Some(factor)),
      ]),
    ])
  let #(_, effects) =
    support.press_as(
      plans:,
      state: cast_state.new(),
      caster: novice(),
      bag: bag_of_base_3,
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 135_954)
  let assert [#(started, modifier)] = support.property_starts(effects:)
  assert started == source
  assert modifier
    == Change(
      property: UnitProperty2Id(102),
      mode: 3,
      multiplier: 1.0,
      flat: 8.5,
      per_level: 0.0,
    )
    as "the row's own flat 0.0 plus the factor's amount, 7.0 + 1.5"
  // The held property reads the amount: base 0.0 x 1.0 + 8.5.
  let #(held, _) =
    unit_properties.apply(
      properties: properties_support.fresh(level: 1),
      source:,
      modifier:,
    )
  assert unit_properties.value(properties: held, property: UnitProperty2Id(102))
    == 8.5
    as "the caster's property holds the amount"
  // The same row with no factor changes nothing of its flat.
  let plain =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [
        own_row(id: 135_954, factor: None),
      ]),
    ])
  let #(_, plain_effects) =
    support.press_as(
      plans: plain,
      state: cast_state.new(),
      caster: novice(),
      bag: bag_of_base_3,
      at: 1000,
    )
  let assert [#(_, unchanged)] = support.property_starts(effects: plain_effects)
  assert flat_of(unchanged) == 0.0
    as "a row with no factor keeps its own flat amount"
}

/// A 0x9a at the ally of the spell in bag slot `bag_of_base_3`, taken by the rule.
fn pressed_at_ally(
  spell spell: spell_plan.Spell,
  state state: State,
  caster caster: Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    cast.take(
      cast: state,
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 9,
        bag_index: bag_of_base_3,
        target: ally,
        press: 1,
      )),
      caster:,
      plans: support.with_spells(plans: support.plans(), spells: [spell]),
      target_of: fn(unit_id) {
        case unit_id == ally {
          True -> activate.AnotherPlayer
          False -> activate.Unseen
        }
      },
      now: support.at(ms:),
    )
    as "the press in sight is taken"
  taken
}

fn address() -> PlayerAddress {
  PlayerAddress(address: map_support.address(number: 2), unit_id: ally)
}

/// The Esper who sees the ally, with these stats and 1000 Focus (Phantasmal Armor's cost).
fn esper_seeing_the_ally(stats stats: damage.Attacker) -> Caster {
  cast_state.Caster(
    ..support.caster(),
    resources: support.holding_focus(class_id: 3, focus: 1000.0),
    stats:,
    other_players: player_state_support.in_range_of_the_caster(units: [ally]),
    players_in_sight: dict.from_list([#(ally, address())]),
  )
}

pub fn a_struck_players_factor_amount_is_worked_out_from_the_casters_stats_at_the_go_test() -> Nil {
  use <- owned_test.run(10_000)
  // Phantasmal Armor's damage-reduction row 130474 aimed at the ally, holding a factor of
  // parameter 13 with 0.5. The caster has Support Power 13.921875 at the press and 400 at
  // the go: the amount is whole(0.5 x 400) = 200, not whole(0.5 x 13.921875) = 7.
  let factor = factor_of(parameters: [#(13, 0.5)], value_per_point: 0.0)
  let plain =
    support.armor_modifier_row(
      id: support.armor_modifier_id,
      aim: spell_plan.AimsAtPrimaryTarget,
    )
  let assert spell_plan.StruckChange(modifier: armor, aim:) = plain.change
    as "row 130474 is a StruckChange"
  let assert Change(property:, mode:, multiplier:, per_level:, ..) = armor
    as "its modifier is a change"
  let row =
    spell_plan.PropertyModifier(
      ..plain,
      change: spell_plan.StruckChange(modifier: armor, aim:),
      factor: Some(factor),
    )
  let spell = support.armor_spell(rows: [row])
  let at_press = esper_seeing_the_ally(stats: attacker_support.novice())
  let at_go =
    esper_seeing_the_ally(
      stats: damage.Attacker(
        ..attacker_support.novice(),
        support_rating: 1600.0,
      ),
    )
  let #(state, pressed) =
    pressed_at_ally(spell:, state: cast_state.new(), caster: at_press, at: 1000)
  let #(_, went) =
    support.answered_each(
      caster: at_go,
      state:,
      effects: pressed,
      at: 1000,
      struck_of: fn(_) { [] },
      rolls: [],
      poses: dict.new(),
    )
  let told =
    list.filter_map(went, fn(effect) {
      case effect {
        cast_state.OtherPlayerChangeStarts(
          change: player_change.Applies(player_change.Property(modifier:)),
          spell4_id:,
          ..,
        ) -> Ok(#(spell4_id, modifier))
        _ -> Error(Nil)
      }
    })
  assert told
    == [
      #(
        Spell4Id(54_806),
        Change(property:, mode:, multiplier:, flat: 200.0, per_level:),
      ),
    ]
    as "the ally is told the row's change with the amount from the go's caster"
  // A caster of the same row whose go has the press's stats gives the smaller amount.
  let #(small_state, small_pressed) =
    pressed_at_ally(spell:, state: cast_state.new(), caster: at_press, at: 1000)
  let #(_, small_went) =
    support.answered_each(
      caster: at_press,
      state: small_state,
      effects: small_pressed,
      at: 1000,
      struck_of: fn(_) { [] },
      rolls: [],
      poses: dict.new(),
    )
  let assert [#(_, small)] =
    list.filter_map(small_went, fn(effect) {
      case effect {
        cast_state.OtherPlayerChangeStarts(
          change: player_change.Applies(player_change.Property(modifier:)),
          spell4_id:,
          ..,
        ) -> Ok(#(spell4_id, modifier))
        _ -> Error(Nil)
      }
    })
  assert flat_of(small) == 7.0 as "whole(0.5 x 13.921875)"
}

pub fn an_item_spells_type_18_amount_uses_the_items_power_level_test() -> Nil {
  use <- owned_test.run(10_000)
  // A type 18 factor of 1.0 over a property whose valuePerPoint is 10.0 gives 10 x the
  // passed-in value: 65.0 from the level 5 item (6.5), and 53.0 from no item, where the
  // caster's own level 1 value 5.3 stands.
  let factor = factor_of(parameters: [#(18, 1.0)], value_per_point: 10.0)
  let spell =
    support.spell_holding(spell4_id: 250_102, base: 250_102, modifiers: [
      spell_plan.PropertyModifier(
        ..own_row(id: 250_103, factor: Some(factor)),
        row: LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
      ),
    ])
  let amount_from = fn(from) {
    let #(state, started) =
      cast.standing_changed(
        cast: cast_state.new(),
        caster: novice(),
        wanted: [cast_state.Standing(spell:, from:)],
        now: support.at(ms: 1000),
      )
    let #(_, went) =
      support.answered_as(
        caster: novice(),
        state:,
        effects: started,
        at: 1000,
        struck: [],
        rolls: [],
      )
    let assert [#(_, modifier)] =
      support.property_starts(effects: list.append(started, went))
    flat_of(modifier)
  }
  assert float.loosely_equals(
    amount_from(Some(cast_state.Item(item_level: 5, passed_in: 6.5))),
    with: 65.0,
    tolerating: 0.001,
  )
    as "the item's passed-in value, 6.5, times valuePerPoint 10.0"
  assert float.loosely_equals(amount_from(None), with: 53.0, tolerating: 0.001)
    as "no item: the caster's own passed-in value, 5.3"
  Nil
}
