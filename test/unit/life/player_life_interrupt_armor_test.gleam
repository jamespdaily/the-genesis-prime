//// A player's Interrupt Armor (`genesis_prime/unit/life/player_life` `armor_followed`,
//// `properties_changed`, `struck`) beside its properties (`genesis_prime/shared/unit/unit_properties`),
//// as the pure rules they are. Expected values come from these places.
//// - `UnitProperty2.InterruptArmor_Threshold` (44, default 0.0 for a player:
////   `table_rows -- UnitProperty2 44`) is the unit's Interrupt Armor maximum, and a raised
////   maximum is a raised armor: the Soldier's Clear the Lines (Spell4 36861, Spell4Effects
////   78035) raises property 44 by +2 with a type 11 row and no type 52 row, and its
////   tooltip (text 298981) says the Interrupt Armor rises by 2; a creature's armor is its
////   maximum until something wears it down (`creature_control`).
//// - A creature's state removes its row's dataBits03 of armor
////   (`Spell4Effects.effectType.4`: rows 129426 of spell 54595, a 2500 ms Stun removing
////   1). A type 52 row (199192 adds 1, 210820 adds 2 with dataBits01 1,
////   `Spell4Effects.effectType.52`) raises the maximum for its time, and dataBits01 is not
////   used at its end: the armor is cut to the maximum left.
//// - `opcode.0x247.cc_state`: result 5 with the points taken, 6 with 0, 4 with 0 for
////   infinite armor.
//// - Guesses, the server's: no state lands while armor is left, met once for a whole
////   strike; worn armor comes back only with a raised maximum.
//// - `opcode.0x938.interrupt_armor`: stat 21 is the current armor, and the client clamps
////   it to 0 and the maximum when a 0x938 arrives, unless the maximum is -1 (infinite).
////   An armor above a lowered maximum stays until the next 0x938, so the armor is told
////   after the maximum rises and before it falls.
//// - `opcode.0x93a`: an entry carries the property's base and value as 32-bit floats.
//// - The type 11 formula (`Spell4Effects.effectType.11.change`, `unit_properties`): a
////   change is x * 1.0 + n applied in start order, and the same source applied twice is
////   held once.

import character/world_entry_support
import genesis_prime/data/message/crowd_control_result.{
  type CrowdControlResult, TargetInfiniteInterruptArmor,
  TargetInterruptArmorReduced,
}
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/table/id.{Spell4Id, UnitProperty2Id}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell.{type ControlLanded}
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties.{
  type Changed, type Properties, type Source, Change, Changed,
}
import genesis_prime/unit/life/player_life.{
  type Life, OwnInterruptArmor, OwnStateBlocked, Regeneration, ToClient,
  ToViewers,
}
import genesis_prime/unit/out
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/sight/properties as sight_properties
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None}
import root/unit_take_support
import shared/creature/spawn_support
import support/properties_support
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support

const regeneration =
  Regeneration(
    health_fraction: 0.025,
    health_multiplier: 1.0,
    health_tick_ms: 500,
    shield: None,
  )

/// A player of 1 health, the BaseHealth the tests' properties hold, so that a change of
/// the properties lowers nothing but the armor.
fn player() -> Life {
  player_life.new(health: 1, shield: 0, regeneration:)
}

/// A player whose 0x262 lists property 44 with this base and value.
fn with_base(base base: Float) -> Properties {
  let bits = float32.to_bits(base)
  unit_properties.new(
    defaults: properties_support.defaults(),
    listed: [UnitProperty(property_id: 44, base: bits, value: bits)],
    level: 1,
  )
}

/// A player with base 2 for property 44 and its armor: the armor follows the maximum, so
/// the 0x262's 2 is an armor of 2 once the life takes the properties.
fn with_base_2() -> #(Life, Properties) {
  let properties = with_base(base: 2.0)
  let #(life, _) = player_life.properties_changed(life: player(), properties:)
  #(life, properties)
}

/// The change of an Interrupt Armor row of `points`: x * 1.0 + points on property 44.
fn started(
  life life: Life,
  properties properties: Properties,
  source source: Source,
  points points: Int,
) -> #(Life, Properties, List(Changed), List(player_life.Effect)) {
  change(
    life:,
    properties:,
    source:,
    modifier: unit_properties.interrupt_armor_modifier(points:),
  )
}

/// The properties with `modifier` live from `source`, then what the life makes of the new
/// maximum: the life and properties after it, the 0x93a entries the change reports and the
/// life's effects.
fn change(
  life life: Life,
  properties properties: Properties,
  source source: Source,
  modifier modifier: unit_properties.Modifier,
) -> #(Life, Properties, List(Changed), List(player_life.Effect)) {
  let #(properties, changed) =
    unit_properties.apply(properties:, source:, modifier:)
  let #(life, effects) = player_life.properties_changed(life:, properties:)
  #(life, properties, changed, effects)
}

/// The end of `source`'s change: the armor follows the maximum that is left, told first,
/// then the maximum lowered and what the life makes of it. Returns the life and
/// properties after it, the 0x93a entries the change reports and the life's effects in
/// order.
fn ended(
  life life: Life,
  properties properties: Properties,
  source source: Source,
) -> #(Life, Properties, List(Changed), List(player_life.Effect)) {
  let #(without, changed) = unit_properties.remove(properties:, source:)
  let #(life, taken) = player_life.armor_followed(life:, properties: without)
  let #(life, clamped) =
    player_life.properties_changed(life:, properties: without)
  #(life, without, changed, list.append(taken, clamped))
}

/// The two writes of an armor: to the player's client and to each viewer.
fn told(armor armor: Int) -> List(player_life.Effect) {
  [
    ToClient(OwnInterruptArmor(armor:)),
    ToViewers(unit_news.InterruptArmor(armor:)),
  ]
}

fn property_44(base base: Float, value value: Float) -> Changed {
  Changed(property: UnitProperty2Id(44), base:, value:)
}

pub fn an_interrupt_armor_start_raises_the_maximum_then_the_armor_test() -> Nil {
  use <- owned_test.run(5000)
  let #(life, properties, changed, effects) =
    started(
      life: player(),
      properties: properties_support.fresh(level: 1),
      source: cast_support.source_of(cast_id: 1, effect_id: 199_192),
      points: 1,
    )
  assert changed == [property_44(base: 0.0, value: 1.0)]
    as "0x93a {44, base 0.0, value 1.0}: UnitProperty2 44's default is 0.0 and the row adds 1"
  assert unit_properties.entries(changed:)
    == [
      UnitProperty(
        property_id: 44,
        base: float32.to_bits(0.0),
        value: float32.to_bits(1.0),
      ),
    ]
  assert effects == told(armor: 1)
    as "the armor follows the maximum: 0x938 stat 21 = 1 to the player and the news to each viewer, written after the 0x93a the maximum goes in"
  assert player_life.interrupt_armor(life:) == 1
  assert unit_properties.value(
      properties:,
      property: unit_properties.interrupt_armor_threshold,
    )
    == 1.0
}

pub fn an_interrupt_armor_end_that_takes_back_lowers_the_armor_then_the_maximum_test() -> Nil {
  use <- owned_test.run(5000)
  let grant = cast_support.source_of(cast_id: 1, effect_id: 97_340)
  let #(life, properties, _, _) =
    started(
      life: player(),
      properties: properties_support.fresh(level: 1),
      source: grant,
      points: 2,
    )
  assert player_life.interrupt_armor(life:) == 2
  let #(life, properties, changed, effects) =
    ended(life:, properties:, source: grant)
  assert effects == told(armor: 0)
    as "stat 21 = 0 is written with the end, before the maximum falls"
  assert changed == [property_44(base: 0.0, value: 0.0)]
    as "then 0x93a {44, 0.0, 0.0}, which the client's clamp never sees an armor above"
  assert player_life.interrupt_armor(life:) == 0
  assert unit_properties.value(
      properties:,
      property: unit_properties.interrupt_armor_threshold,
    )
    == 0.0
}

pub fn an_interrupt_armor_end_that_keeps_clamps_the_armor_to_the_new_maximum_test() -> Nil {
  use <- owned_test.run(5000)
  // Base 2 and a grant of 3: the maximum 5 and the armor 5, and at the end the maximum is
  // 2 again and the armor follows it. Row 97343's dataBits01 0 keeps the armor, which
  // is not used at its end: the armor is cut to the maximum left.
  let grant = cast_support.source_of(cast_id: 1, effect_id: 97_343)
  let #(life, properties) = with_base_2()
  assert player_life.interrupt_armor(life:) == 2
    as "the armor is the maximum, 2"
  let #(life, properties, _, effects) =
    started(life:, properties:, source: grant, points: 3)
  assert effects == told(armor: 5)
    as "2 and 3 raise the maximum and the armor to 5"
  let #(life, _, changed, effects) = ended(life:, properties:, source: grant)
  assert changed == [property_44(base: 2.0, value: 2.0)]
    as "the maximum falls back to 2"
  assert effects == told(armor: 2)
    as "and the armor goes with it, told before the maximum falls"
  assert player_life.interrupt_armor(life:) == 2
  // With base 0 the same grant leaves nothing: 1 and then 0.
  let #(life, properties, _, effects) =
    started(
      life: player(),
      properties: properties_support.fresh(level: 1),
      source: grant,
      points: 1,
    )
  assert effects == told(armor: 1)
  let #(life, _, _, effects) = ended(life:, properties:, source: grant)
  assert effects == told(armor: 0)
  assert player_life.interrupt_armor(life:) == 0
}

pub fn two_interrupt_armor_grants_add_and_end_one_at_a_time_test() -> Nil {
  use <- owned_test.run(5000)
  let first = cast_support.source_of(cast_id: 1, effect_id: 97_340)
  let second = cast_support.source_of(cast_id: 1, effect_id: 97_341)
  let properties = properties_support.fresh(level: 1)
  let #(life, properties, _, _) =
    started(life: player(), properties:, source: first, points: 1)
  let #(life, properties, changed, effects) =
    started(life:, properties:, source: second, points: 2)
  assert changed == [property_44(base: 0.0, value: 3.0)]
    as "x * 1.0 + 1, then x * 1.0 + 2 in start order: 3"
  assert effects == told(armor: 3)
  let #(life, properties, changed, effects) =
    ended(life:, properties:, source: first)
  assert effects == told(armor: 2)
    as "the +1 ends and the armor follows the maximum"
  assert changed == [property_44(base: 0.0, value: 2.0)]
    as "the maximum is the +2 alone"
  assert player_life.interrupt_armor(life:) == 2
  let #(life, _, _, effects) = ended(life:, properties:, source: second)
  assert effects == told(armor: 0)
  assert player_life.interrupt_armor(life:) == 0
}

pub fn a_source_started_twice_is_held_once_and_ended_once_test() -> Nil {
  use <- owned_test.run(5000)
  let grant = cast_support.source_of(cast_id: 1, effect_id: 199_192)
  let #(life, properties, _, _) =
    started(
      life: player(),
      properties: properties_support.fresh(level: 1),
      source: grant,
      points: 1,
    )
  let #(life, properties, changed, effects) =
    started(life:, properties:, source: grant, points: 1)
  assert changed == [] && effects == []
    as "a later go of the same cast names the same source again: nothing changes, nothing is written"
  assert player_life.interrupt_armor(life:) == 1
  let #(life, properties, _, effects) = ended(life:, properties:, source: grant)
  assert effects == told(armor: 0)
  let #(life, _, changed, effects) = ended(life:, properties:, source: grant)
  assert changed == [] && effects == []
    as "an end for a source no longer held changes nothing"
  assert player_life.interrupt_armor(life:) == 0
}

pub fn a_type_11_raising_property_44_raises_the_armor_too_test() -> Nil {
  use <- owned_test.run(5000)
  // The Soldier's Clear the Lines (Spell4 36861, row 78035): x * 1.0 + 2 on property 44
  // with no type 52 row, and its tooltip says the Interrupt Armor rises by 2 (text 298981).
  let row = cast_support.source_of(cast_id: 1, effect_id: 78_035)
  let #(life, properties, changed, effects) =
    change(
      life: player(),
      properties: properties_support.fresh(level: 1),
      source: row,
      modifier: Change(
        property: UnitProperty2Id(44),
        mode: 3,
        multiplier: 1.0,
        flat: 2.0,
        per_level: 0.0,
      ),
    )
  assert changed == [property_44(base: 0.0, value: 2.0)]
  assert effects == told(armor: 2)
    as "stat 21 rises with the maximum, 0x938 to the player and the news to each viewer"
  assert player_life.interrupt_armor(life:) == 2
  let #(life, _, _, effects) = ended(life:, properties:, source: row)
  assert effects == told(armor: 0) as "and falls with it"
  assert player_life.interrupt_armor(life:) == 0
}

pub fn a_lowered_interrupt_armor_maximum_from_a_property_change_lowers_the_armor_test() -> Nil {
  use <- owned_test.run(5000)
  // A type 11 row on property 44 (x 1.0 + 5), an armor row of 3 on top of it, the armor
  // row's end, then the type 11's end.
  let type_11 = cast_support.source_of(cast_id: 1, effect_id: 99_011)
  let grant = cast_support.source_of(cast_id: 1, effect_id: 99_052)
  let #(life, properties, _, effects) =
    change(
      life: player(),
      properties: properties_support.fresh(level: 1),
      source: type_11,
      modifier: Change(
        property: unit_properties.interrupt_armor_threshold,
        mode: 3,
        multiplier: 1.0,
        flat: 5.0,
        per_level: 0.0,
      ),
    )
  assert effects == told(armor: 5)
  let #(life, properties, _, effects) =
    started(life:, properties:, source: grant, points: 3)
  assert effects == told(armor: 8)
  let #(life, properties, _, effects) = ended(life:, properties:, source: grant)
  assert effects == told(armor: 5)
    as "the armor row's end lowers the maximum from 8 to 5 and the armor with it"
  let #(life, _, changed, effects) = ended(life:, properties:, source: type_11)
  assert changed == [property_44(base: 0.0, value: 0.0)]
  assert effects == told(armor: 0)
    as "the type 11's end takes the maximum to 0 and the armor with it, and the player and its viewers are told"
  assert player_life.interrupt_armor(life:) == 0
}

pub fn an_infinite_maximum_does_not_clamp_the_armor_test() -> Nil {
  use <- owned_test.run(5000)
  // -1 is no clamp (`opcode.0x938.interrupt_armor`): there is no number for the armor to
  // follow, so it shows 0 and nothing is written for it, and a change of the properties
  // that leaves the maximum infinite changes nothing either.
  let infinite = with_base(base: -1.0)
  let #(life, effects) =
    player_life.properties_changed(life: player(), properties: infinite)
  assert player_life.interrupt_armor(life:) == 0 && effects == []
  let #(life, effects) =
    player_life.properties_changed(life:, properties: infinite)
  assert player_life.interrupt_armor(life:) == 0 && effects == []
}

// ---- a state meets the armor ----

/// The stun of the creature's attack Spell4 54595: Spell4Effects 129426
/// (`table_rows -- Spell4Effects 129426`), Stun for 2500 ms, dataBits03 1.
fn stun() -> ControlLanded {
  stun_removing(1)
}

/// The same stun removing this much armor.
fn stun_removing(armor_removed: Int) -> ControlLanded {
  strike_tell.ControlLanded(
    tell: strike_tell.ControlTell(
      effect_id: 129_426,
      instance_id: 4097,
      row: crowd_control.Row(
        state: crowd_control_state.Stun,
        delay_ms: 0,
        lasts: lasts.For(duration_ms: 2500),
        armor_removed:,
      ),
      keeps_full_length: False,
      throw: None,
    ),
    ends_at_ms: lasts.EndsAtMs(ms: 2500),
    interrupted: None,
  )
}

/// The creature's strike of cast `cast_id` with these states and this offence.
fn met_by(
  life life: Life,
  defence defence: hit.Defence,
  offence offence: hit.Offence,
  states states: List(ControlLanded),
  cast_id cast_id: Int,
) -> #(Life, List(player_life.Effect)) {
  player_life.struck(
    life:,
    defence:,
    strike: strike_tell.Strike(
      key: strike_tell.Key(
        cast_id:,
        occasion: strike_tell.AtGo(phase: 0),
        unit_id: player_life_support.own_unit,
      ),
      from: player_life_support.beast(),
      striker: strike_tell.CreatureStriker(
        unit_id: 7,
        spell4_id: Spell4Id(54_595),
      ),
      offence:,
      controls: [],
      gates: [],
      stack: None,
    ),
    states:,
    rolls: player_life_support.rolls,
    place: player_life_support.place(),
  )
}

/// A strike of these states and no blows.
fn states_only(
  life life: Life,
  states states: List(ControlLanded),
  cast_id cast_id: Int,
) -> #(Life, List(player_life.Effect)) {
  met_by(
    life:,
    defence: player_life_support.defence(),
    offence: player_life_support.without_blows(),
    states:,
    cast_id:,
  )
}

/// A strike of these states with the Beast's blow.
fn with_blows(
  life life: Life,
  states states: List(ControlLanded),
  cast_id cast_id: Int,
) -> #(Life, List(player_life.Effect)) {
  met_by(
    life:,
    defence: player_life_support.defence(),
    offence: spawn_support.beast_attack().offence,
    states:,
    cast_id:,
  )
}

/// A living player of 100 health with the armor of a row of `points` from `source`.
fn armed(source source: Source, points points: Int) -> #(Life, Properties) {
  let bits = float32.to_bits(100.0)
  let properties =
    unit_properties.new(
      defaults: properties_support.defaults(),
      listed: [UnitProperty(property_id: 7, base: bits, value: bits)],
      level: 1,
    )
  let life = player_life.new(health: 100, shield: 0, regeneration:)
  let #(life, _) = player_life.properties_changed(life:, properties:)
  let #(life, properties, _, _) = started(life:, properties:, source:, points:)
  assert player_life.interrupt_armor(life:) == points
  #(life, properties)
}

/// The type 52 row 199192 of one point (`table_rows -- Spell4Effects 199192`) from a cast.
fn one_point(cast_id cast_id: Int) -> Source {
  cast_support.source_of(cast_id:, effect_id: 199_192)
}

/// The type 52 row 210820 of two points (`table_rows -- Spell4Effects 210820`).
fn two_points() -> Source {
  cast_support.source_of(cast_id: 1, effect_id: 210_820)
}

/// What the effects say of the armor and the states, in order.
fn of_armor(effects: List(player_life.Effect)) -> List(player_life.Effect) {
  list.filter(effects, fn(effect) {
    case effect {
      ToClient(OwnStateBlocked(..))
      | ToClient(OwnInterruptArmor(..))
      | ToViewers(unit_news.InterruptArmor(..))
      | player_life.StatesLanded(..) -> True
      _ -> False
    }
  })
}

/// The states each answer among the effects lists.
fn answered_states(
  effects: List(player_life.Effect),
) -> List(List(ControlLanded)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      player_life.Answer(
        answered: strike_tell.Answered(
          outcome: strike_tell.Landed(controls:, ..),
          ..,
        ),
        ..,
      ) -> Ok(controls)
      _ -> Error(Nil)
    }
  })
}

/// The combat log line of the stun the player's armor met.
fn line(points: Int, result: CrowdControlResult) -> player_life.Effect {
  ToClient(OwnStateBlocked(
    caster_unit_id: 7,
    spell4_id: Spell4Id(54_595),
    state: crowd_control_state.Stun,
    points:,
    result:,
  ))
}

/// The line of a stun that took one point.
fn took_one() -> player_life.Effect {
  line(1, TargetInterruptArmorReduced)
}

pub fn a_state_landing_on_a_player_with_armor_takes_the_rows_armor_and_does_not_land_test() -> Nil {
  use <- owned_test.run(5000)
  let #(life, _) = armed(source: one_point(1), points: 1)
  let #(after, effects) = with_blows(life:, states: [stun()], cast_id: 2)
  assert player_life.health(life: after) < 100 as "the blow lands all the same"
  assert player_life.health(life: after) > 0 as "and leaves the player alive"
  assert of_armor(effects) == [took_one(), ..told(armor: 0)]
    as "with blows: the log line, then stat 21 = 0, and no state lands"
  assert answered_states(effects) == [[]] as "the answer lists no state"
  assert player_life.interrupt_armor(life: after) == 0
  let #(after, effects) = states_only(life:, states: [stun()], cast_id: 2)
  assert of_armor(effects) == [took_one(), ..told(armor: 0)]
    as "states alone: the same"
  assert answered_states(effects) == [[]]
  assert player_life.interrupt_armor(life: after) == 0
}

pub fn a_state_landing_with_no_armor_left_lands_test() -> Nil {
  use <- owned_test.run(5000)
  let #(life, _) = armed(source: one_point(1), points: 1)
  let #(life, _) = states_only(life:, states: [stun()], cast_id: 2)
  assert player_life.interrupt_armor(life:) == 0 as "the first took the point"
  let #(_, effects) = states_only(life:, states: [stun()], cast_id: 3)
  assert of_armor(effects)
    == [player_life.StatesLanded(cast_id: 3, states: [stun()])]
    as "the second stun lands, with no log line and no stat 21"
  assert answered_states(effects) == [[stun()]]
}

pub fn infinite_armor_blocks_a_state_and_takes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  // Spell4Effects 83071: a type 11 row, x * 0.0 + -1.0 on property 44.
  let #(life, _, _, _) =
    change(
      life: player(),
      properties: properties_support.fresh(level: 1),
      source: cast_support.source_of(cast_id: 1, effect_id: 83_071),
      modifier: Change(
        property: unit_properties.interrupt_armor_threshold,
        mode: 3,
        multiplier: 0.0,
        flat: -1.0,
        per_level: 0.0,
      ),
    )
  let #(_, effects) = states_only(life:, states: [stun()], cast_id: 2)
  assert of_armor(effects) == [line(0, TargetInfiniteInterruptArmor)]
    as "the line says infinite armor, and no stat 21 is written"
  assert answered_states(effects) == [[]]
}

pub fn a_strike_whose_states_do_not_land_takes_no_armor_from_a_player_test() -> Nil {
  use <- owned_test.run(5000)
  // Deflected.
  let #(life, _) = armed(source: one_point(1), points: 1)
  let #(life, effects) =
    met_by(
      life:,
      defence: hit.Defence(..player_life_support.defence(), deflect_chance: 1.0),
      offence: spawn_support.beast_attack().offence,
      states: [stun()],
      cast_id: 2,
    )
  assert of_armor(effects) == [] as "a deflected strike takes no armor"
  let #(_, effects) = states_only(life:, states: [stun()], cast_id: 3)
  assert of_armor(effects) == [took_one(), ..told(armor: 0)]
    as "the point is there for the next stun"
  // The killing blow, then a strike on the dead player.
  let #(life, _, _, _) =
    started(
      life: player(),
      properties: properties_support.fresh(level: 1),
      source: one_point(1),
      points: 1,
    )
  let #(life, effects) = with_blows(life:, states: [stun()], cast_id: 2)
  assert player_life.state(life:) == player_life.Dead
  assert of_armor(effects) == [] as "a killing blow takes no armor"
  let #(life, effects) = states_only(life:, states: [stun()], cast_id: 3)
  assert of_armor(effects) == [] as "nor does a strike on a dead player"
  let #(life, _) = player_life.came_back(life:)
  let #(_, effects) = states_only(life:, states: [stun()], cast_id: 4)
  assert of_armor(effects) == [took_one(), ..told(armor: 0)]
    as "the point is there when it has come back"
}

pub fn armor_a_type_52_row_gave_a_player_wears_down_and_comes_back_test() -> Nil {
  use <- owned_test.run(5000)
  // The grant ends worn out, and a new one gives its full armor.
  let #(life, properties) = armed(source: one_point(1), points: 1)
  let #(life, _) = states_only(life:, states: [stun()], cast_id: 2)
  assert player_life.interrupt_armor(life:) == 0
    as "the stun wore the armor out"
  let #(life, properties, _, effects) =
    ended(life:, properties:, source: one_point(1))
  assert effects == [] as "the armor is 0 already, so nothing is told"
  let #(life, _, _, effects) =
    started(life:, properties:, source: one_point(3), points: 1)
  assert effects == told(armor: 1) as "the next grant gives its armor in full"
  assert player_life.interrupt_armor(life:) == 1
  // A second grant adds its own points to the worn armor.
  let #(life, properties) = armed(source: one_point(1), points: 1)
  let #(life, _) = states_only(life:, states: [stun()], cast_id: 2)
  let #(_, _, _, effects) =
    started(life:, properties:, source: two_points(), points: 2)
  assert effects == told(armor: 2) as "2 more on a worn 0, not the maximum 3"
  // The same source again while it is live adds nothing.
  let #(life, properties) = armed(source: two_points(), points: 2)
  let #(life, _) = states_only(life:, states: [stun()], cast_id: 2)
  let #(life, _, _, effects) =
    started(life:, properties:, source: two_points(), points: 2)
  assert effects == []
  assert player_life.interrupt_armor(life:) == 1 as "the armor stays worn"
}

pub fn a_worn_armor_is_cut_to_the_maximum_when_a_grant_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit_settings = unit_take_support.the_unit_settings()
  let now = world_entry_support.now()
  let grant = fn(unit, source, points) {
    sight_properties.started(
      entered: unit,
      unit_settings:,
      now:,
      source:,
      modifier: unit_properties.interrupt_armor_modifier(points:),
    ).0
  }
  let unit =
    unit_take_support.entered()
    |> grant(one_point(1), 1)
    |> grant(two_points(), 2)
  let #(life, _) = states_only(life: unit.life, states: [stun()], cast_id: 2)
  assert player_life.interrupt_armor(life:) == 2 as "3, worn by the stun"
  let unit = unit_state.State(..unit, life:)
  let #(unit, outs) =
    sight_properties.ended(
      entered: unit,
      unit_settings:,
      now:,
      source: two_points(),
    )
  assert player_life.interrupt_armor(life: unit.life) == 1
    as "the maximum is 1 again and the armor is cut to it"
  let written =
    list.filter_map(outs, fn(sent) {
      case sent {
        out.Write(frame:)
          if frame.message_id == 0x0938 || frame.message_id == 0x093A
        -> Ok(frame)
        _ -> Error(Nil)
      }
    })
  let one = float32.to_bits(1.0)
  assert written
    == [
      connection_frames.own_unit_frame(
        entered: unit,
        now:,
        written: OwnInterruptArmor(armor: 1),
      ),
      connection_frames.properties_changed_frame(
        unit_id: unit.unit_id,
        properties: [
          UnitProperty(property_id: 44, base: float32.to_bits(0.0), value: one),
        ],
      ),
    ]
    as "one stat 21, before the 0x93a"
}

pub fn a_worn_armor_stays_when_other_properties_change_test() -> Nil {
  use <- owned_test.run(5000)
  let #(life, properties) = armed(source: two_points(), points: 2)
  let #(life, _) = states_only(life:, states: [stun()], cast_id: 2)
  assert player_life.interrupt_armor(life:) == 1
  // The gear changes a base, and property 44 is as it was.
  let #(geared, _) =
    unit_properties.rebased(properties:, bases: [
      #(unit_properties.base_health, 200.0),
    ])
  let #(life, effects) =
    player_life.gear_changed(life:, properties: geared, shield: None)
  assert of_armor(effects) == [] && player_life.interrupt_armor(life:) == 1
    as "a gear change leaves the worn armor"
  // Death and coming back while the grant lives.
  let #(life, effects) =
    met_by(
      life:,
      defence: player_life_support.defence(),
      offence: hit.Offence(
        ..spawn_support.beast_attack().offence,
        blows: list.repeat(spawn_support.beast_attack().offence.blows, 100)
          |> list.flatten,
      ),
      states: [],
      cast_id: 3,
    )
  assert player_life.state(life:) == player_life.Dead
  let dying = of_armor(effects)
  let #(life, effects) = player_life.came_back(life:)
  assert dying == [] && of_armor(effects) == []
  assert player_life.interrupt_armor(life:) == 1
    as "death and coming back leave the worn armor of a grant that stays"
  // The maximum goes to infinite and back.
  let infinite = cast_support.source_of(cast_id: 1, effect_id: 83_071)
  let #(life, geared, _, effects) =
    change(
      life:,
      properties: geared,
      source: infinite,
      modifier: Change(
        property: unit_properties.interrupt_armor_threshold,
        mode: 3,
        multiplier: 0.0,
        flat: -1.0,
        per_level: 0.0,
      ),
    )
  assert effects |> of_armor == told(armor: 0) as "an infinite maximum shows 0"
  let #(life, _, _, effects) =
    ended(life:, properties: geared, source: infinite)
  assert of_armor(effects) == told(armor: 2)
    as "the maximum is a number again, and the armor is all of it"
  assert player_life.interrupt_armor(life:) == 2
}
