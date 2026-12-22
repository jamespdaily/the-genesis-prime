//// An Esper's Spectral Form on the game connection (`genesis_prime/connection/connection`), on
//// the client's tables: the Interrupt Armor its child gives, what the player's client
//// and its viewers are told, and what a viewer that arrives while it holds is created
//// with. Expected values come from these places.
//// - Spell4Effects 199192 (`table_rows -- Spell4Effects spellId=76766`): +1 Interrupt
////   Armor for 5000 ms, dataBits01 0, aimed at the primary target of 76766, which
////   Proxy 178143 of Spectral Form (58586) starts on the caster; the client refuses
////   Spectral Form out of combat (Prerequisite 903, `Spell4.58586`).
//// - `opcode.0x938.interrupt_armor`: stat 21 is the current armor, which the client
////   clamps to 0 and the unit's maximum (UnitProperty2 44, default 0.0) when a 0x938
////   arrives, and the create's stat list sets it; so the maximum (0x93a, `opcode.0x93a`)
////   is sent before the armor rises and the armor before the maximum falls.
//// - `opcode.0x93a.other_unit` and `opcode.0x938`: a viewer is told the same entries
////   as the unit's owner, as the news `PropertiesChanged` and `InterruptArmor`.
//// - `Class` row 3 is the Esper (`game_connection_innate_test`).
//// - Spell4Effects 129426 (`table_rows -- Spell4Effects 129426`): the Stun of a creature's
////   Spell4 54595, 2500 ms, dataBits03 1: the Interrupt Armor it removes.
//// - `opcode.0x247.cc_state` and `opcode.0x87f`: the log line of a state the armor met, with
////   the armor it hit and the result 5, and the state applied to a unit.
//// Skipped where the client's tables are not on the machine.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/combat_log.{CombatLog}
import genesis_prime/data/message/combat_log_cc_state.{CombatLogCcState}
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/crowd_control_result.{type CrowdControlResult}
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_cc_state_applied
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/message/unit_property.{type UnitProperty, UnitProperty}
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed
import genesis_prime/data/message/unit_stat_interrupt_armor.{
  UnitStatInterruptArmor,
}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news.{
  type News, InterruptArmor, PropertiesChanged,
}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{None}
import support/client_tables
import support/game_connection_support as support
import tools/owned_test
import unit/life/player_life_support
import unitest

/// Property 44 as a 0x93a entry: its base and value as 32-bit floats.
fn property_44(base base: Float, value value: Float) -> UnitProperty {
  UnitProperty(
    property_id: 44,
    base: float32.to_bits(base),
    value: float32.to_bits(value),
  )
}

/// The player's own armor writes among a step's frames, in order: each 0x93a entry of
/// property 44 as the entry and each 0x938 of stat 21 as the armor; with them the log line
/// of a state (0x247 type 1) and a state applied (0x87f).
type Written {
  Maximum(entry: UnitProperty)
  Armor(value: Int)
  Logged(armor_hit: Int, result: CrowdControlResult)
  Stunned
}

fn written(taken taken: ConnectionStep(Request)) -> List(Written) {
  list.flat_map(support.heard(taken, support.keyed()), written_by)
}

/// What one frame writes of the armor.
fn written_by(frame frame: Frame) -> List(Written) {
  case frame.message_id {
    0x093A -> {
      let assert Ok(changed) = unit_properties_changed.decode(frame.body)
        as "a 0x93a decodes"
      list.filter(changed.properties, fn(entry) { entry.property_id == 44 })
      |> list.map(fn(entry) { Maximum(entry:) })
    }
    0x0938 -> {
      let assert Ok(changed) = unit_stat_changed.decode(frame.body)
        as "a 0x938 decodes"
      armor_of(change: changed.change)
    }
    0x0247 -> {
      let assert Ok(CombatLog(entry:)) = combat_log.decode(frame.body)
        as "a 0x247 decodes"
      case entry {
        combat_log_entry.CcState(CombatLogCcState(
          interrupt_armor_hit:,
          result:,
          ..,
        )) -> [Logged(armor_hit: interrupt_armor_hit, result:)]
        _ -> []
      }
    }
    id if id == unit_cc_state_applied.message_id -> [Stunned]
    _ -> []
  }
}

/// The armor a 0x938 carries, none for another stat.
fn armor_of(change change: unit_stat_change.UnitStatChange) -> List(Written) {
  case change {
    unit_stat_change.InterruptArmor(UnitStatInterruptArmor(value:)) -> [
      Armor(value:),
    ]
    unit_stat_change.Shield(..)
    | unit_stat_change.Absorption(..)
    | unit_stat_change.Level(..)
    | unit_stat_change.Sheathed(..) -> []
  }
}

/// The armor news among what a viewer is told: the maximum's entry and the armor.
fn armor_news(steps steps: List(ConnectionStep(Request))) -> List(News) {
  list.flat_map(steps, fn(taken) { support.news_broadcast(taken) })
  |> list.filter(fn(news) {
    list.contains(
      [
        PropertiesChanged(properties: [property_44(base: 0.0, value: 1.0)]),
        PropertiesChanged(properties: [property_44(base: 0.0, value: 0.0)]),
        InterruptArmor(armor: 1),
        InterruptArmor(armor: 0),
      ],
      news,
    )
  })
}

/// An Esper in the world, in a fight (Spectral Form asks for one), watched by viewer 2.
fn esper_in_a_fight() -> game_connection.State {
  let #(state, _) =
    support.entered_on_the_clients_tables(class_id: 3, saved_health: None)
  let state = support.watched_by(state:, viewers: [2])
  let #(state, _) =
    support.feed(
      state:,
      event: support.foe(strike_tell.Threatened(unit_id: 7, life: 3)),
    )
  state
}

/// The Esper's innate, at bag index 3, pressed at 1000 ms, and the cast timers it
/// leads to up to `until_ms`.
fn spectral_form_until(
  state state: game_connection.State,
  until_ms until_ms: Int,
) -> #(game_connection.State, List(ConnectionStep(Request))) {
  support.pressed_until(
    state:,
    bag_index: 3,
    client_cast_id: 1,
    ms: 1000,
    until_ms:,
  )
}

pub fn an_esper_pressing_spectral_form_shows_one_interrupt_armor_for_five_seconds_to_itself_and_its_viewers_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let state = esper_in_a_fight()
  // The child's armor starts in the press's own millisecond or just after it and ends
  // 5000 ms later: nothing has ended by 5900 ms, everything has by 20000.
  let #(_, early) = spectral_form_until(state:, until_ms: 5900)
  assert list.flat_map(early, fn(taken) { written(taken:) })
    == [Maximum(entry: property_44(base: 0.0, value: 1.0)), Armor(value: 1)]
    as "0x93a {44, 0, 1} then 0x938 stat 21 = 1: the maximum first, which the client's clamp needs"
  assert armor_news(steps: early)
    == [
      PropertiesChanged(properties: [property_44(base: 0.0, value: 1.0)]),
      InterruptArmor(armor: 1),
    ]
    as "a viewer gets the same two in the same order"
  let #(_, whole) = spectral_form_until(state:, until_ms: 20_000)
  assert list.flat_map(whole, fn(taken) { written(taken:) })
    == [
      Maximum(entry: property_44(base: 0.0, value: 1.0)),
      Armor(value: 1),
      Armor(value: 0),
      Maximum(entry: property_44(base: 0.0, value: 0.0)),
    ]
    as "after 5000 ms 0x938 stat 21 = 0 then 0x93a {44, 0, 0}: the armor first, then the maximum"
  assert armor_news(steps: whole)
    == [
      PropertiesChanged(properties: [property_44(base: 0.0, value: 1.0)]),
      InterruptArmor(armor: 1),
      InterruptArmor(armor: 0),
      PropertiesChanged(properties: [property_44(base: 0.0, value: 0.0)]),
    ]
    as "and the viewer gets the same four in the same order"
}

pub fn a_viewer_arriving_while_the_armor_holds_is_created_with_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(holding, _) =
    spectral_form_until(state: esper_in_a_fight(), until_ms: 5900)
  let created = support.created_for(state: holding, viewer: 4)
  assert unit_fields.stat(tail: created.tail, stat_id: 21) == Ok(1)
    as "stat 21 is listed while the armor is above 0 (opcode.0x938.interrupt_armor: the create's stat list sets it)"
  assert list.find(created.tail.properties, fn(property) {
      property.property_id == 44
    })
    == Ok(property_44(base: 0.0, value: 1.0))
    as "and property 44 is at the maximum the armor needs, which the client holds as sent"
  // Once it has ended the next viewer is created with neither.
  let #(ended, _) =
    spectral_form_until(state: esper_in_a_fight(), until_ms: 20_000)
  let later = support.created_for(state: ended, viewer: 5)
  assert unit_fields.stat(tail: later.tail, stat_id: 21) == Error(Nil)
    as "no armor, no stat 21"
}

/// The creature's stun of Spell4 54595 (Spell4Effects 129426) as its cast `cast_id`
/// strikes the player.
fn stun_strikes(
  state state: game_connection.State,
  cast_id cast_id: Int,
  ms ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.at(
    state:,
    ms:,
    event: support.a_strike_with(
      striker: strike_tell.CreatureStriker(
        unit_id: 7,
        spell4_id: Spell4Id(54_595),
      ),
      offence: player_life_support.without_blows(),
      unit_id: support.own_unit_id,
      cast_id:,
      controls: [
        strike_tell.ControlTell(
          effect_id: 129_426,
          instance_id: 4096 + cast_id,
          row: crowd_control.Row(
            state: crowd_control_state.Stun,
            delay_ms: 0,
            lasts: lasts.For(duration_ms: 2500),
            armor_removed: 1,
          ),
          keeps_full_length: False,
          throw: None,
        ),
      ],
    ),
  )
}

pub fn a_creatures_stun_on_an_armored_esper_takes_the_armor_and_the_next_one_lands_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(holding, _) =
    spectral_form_until(state: esper_in_a_fight(), until_ms: 5900)
  let #(worn, first) = stun_strikes(state: holding, cast_id: 1, ms: 5900)
  assert written(taken: first)
    == [
      Logged(
        armor_hit: 1,
        result: crowd_control_result.TargetInterruptArmorReduced,
      ),
      Armor(value: 0),
    ]
    as "the log line, then stat 21 = 0, and no 0x87f: the stun does not land"
  let #(_, second) = stun_strikes(state: worn, cast_id: 2, ms: 5950)
  assert written(taken: second) == [Stunned]
    as "with no armor left the next stun lands, with no line and no stat 21"
}
