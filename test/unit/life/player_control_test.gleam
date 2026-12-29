//// The crowd-control states a creature's strike puts on a player
//// (`genesis_prime/unit/life/player_control`), as the pure rule it is. Expected values
//// come from these places.
//// - A state's length is the row's durationTime scaled by the target's level, its CC
////   Resilience (property 64) and its CC Duration Modifier (property 165)
////   (`CCStateSetEffectLifetime`, GameFormula 1274: datafloat0 50, datafloat01 0.005,
////   datafloat02 25, datafloat03 3500, datalint01 40). With k = 50 / level x 0.005 and a
////   rating R under 25, p = k x R; from 25 on, p = cos(R' / (3500 + R') x pi / 2) x R' x k
////   + 25 with R' = R - 25 / k; p stops at 40; the length is durationTime x
////   clamp(modifier - p x 0.01, 0, 2) rounded as trunc(x + 0.5). The numbers in the table
////   below are that formula worked by hand.
//// - Spell 57627's Stun row 138106 lasts 4,500 ms and spell 65982's Knockdown row 164624
////   lasts 2,000 ms (`table_rows -- Spell4Effects 138106 164624`).
//// - The client ends a state only by a 0x880 and clears its states when the unit dies
////   (`opcode.0x880`); the instance id names one effect (`cc_state.instance_id`).

import genesis_prime/data/message/crowd_control_state.{Knockdown, Stun}
import genesis_prime/shared/combat/strike_tell.{
  type ControlLanded, type ControlTell, ControlLanded, ControlTell, Landed,
  Refused,
}
import genesis_prime/shared/spell/crowd_control.{Row}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties.{type Properties}
import genesis_prime/unit/life/player_control
import genesis_prime/unit/life/player_life
import gleam/list
import gleam/option.{None}
import shared/creature/spawn_support
import support/properties_support
import tools/owned_test
import unit/life/player_life_support

/// The creature's unit 7 told the Stun first and the Knockdown second.
const stun_id = 28_673

const knockdown_id = 28_674

/// The cast of the creature's strike.
const cast_id = 2_147_500_100

fn stun_tell(duration_ms: Int) -> ControlTell {
  ControlTell(
    keeps_full_length: False,
    effect_id: 138_106,
    instance_id: stun_id,
    row: Row(
      state: Stun,
      delay_ms: 0,
      lasts: lasts.For(duration_ms:),
      armor_removed: 1,
    ),
    throw: None,
  )
}

fn knockdown_tell() -> ControlTell {
  ControlTell(
    keeps_full_length: False,
    effect_id: 164_624,
    instance_id: knockdown_id,
    row: Row(
      state: Knockdown,
      delay_ms: 0,
      lasts: lasts.For(duration_ms: 2000),
      armor_removed: 1,
    ),
    throw: None,
  )
}

/// A level-1 player's properties at their defaults.
fn plain() -> Properties {
  properties_support.fresh(level: 1)
}

/// The player holding the Stun and then the Knockdown a strike landed at 10,000 ms, and the
/// effects of holding them.
fn holding_both() -> #(player_control.State, List(player_control.Effect)) {
  let landed =
    player_control.proposed(
      told: [stun_tell(4500), knockdown_tell()],
      properties: plain(),
      level: 1,
      now_ms: 10_000,
    )
  player_control.hold(state: player_control.new(), cast_id:, landed:)
}

pub fn a_landed_state_is_held_with_its_end_time_and_answered_with_a_control_landed_test() -> Nil {
  use <- owned_test.run(60_000)
  let landed =
    player_control.proposed(
      told: [stun_tell(4500)],
      properties: plain(),
      level: 1,
      now_ms: 10_000,
    )
  assert landed
    == [
      ControlLanded(
        tell: stun_tell(4500),
        ends_at_ms: lasts.EndsAtMs(ms: 14_500),
        interrupted: None,
      ),
    ]
    as "a Stun of 4,500 ms struck at 10,000 ms ends at 14,500 ms: the end time, not the duration"
  let #(life, effects) =
    player_life_support.struck_carrying(
      life: player_life_support.alive(),
      offence: player_life_support.without_blows(),
      states: landed,
      cast_id:,
    )
  assert list.filter(effects, fn(effect) {
      case effect {
        player_life.StatesLanded(..) | player_life.Answer(..) -> True
        _ -> False
      }
    })
    == [
      player_life.StatesLanded(cast_id:, states: landed),
      player_life.Answer(
        unit_id: 7,
        life: 3,
        spell4_id: spawn_support.beast_attack().spell4_id,
        answered: strike_tell.Answered(
          key: strike_tell.Key(
            cast_id:,
            occasion: strike_tell.AtGo(phase: 0),
            unit_id: player_life_support.own_unit,
          ),
          outcome: Landed(
            descriptions: [],
            controls: landed,
            armor_removed: 0,
            gates_passed: [],
            stack: None,
          ),
        ),
      ),
    ]
    as "the strike lands the state and the answer lists it as a ControlLanded"
  assert player_life.health(life:) == 736
    as "a strike of states alone takes no health"
  let #(state, held) =
    player_control.hold(state: player_control.new(), cast_id:, landed:)
  assert held
    == [
      player_control.OwnHeld(state: Stun, instance_id: stun_id),
      player_control.ToViewers(news: unit_news.CrowdControlApplied(
        state: Stun,
        instance_id: stun_id,
      )),
      player_control.StartTimer(
        timer: player_control.timer_of(number: 1),
        ends_at_ms: 14_500,
      ),
    ]
    as "0x87f to the own client, the viewers' news, and a timer that carries the control's own end time"
  assert player_control.states(state:) == [Stun] as "the player holds the Stun"
}

pub fn a_states_length_is_scaled_by_the_players_level_resilience_and_duration_modifier_unless_flag_2_test() -> Nil {
  use <- owned_test.run(60_000)
  // (level, CC Resilience, CC Duration Modifier, durationTime, the length that results)
  let table = [
    #(1, 0.0, 1.0, 4500, 4500),
    #(1, 20.0, 1.0, 4500, 4275),
    #(2, 20.0, 1.0, 2000, 1950),
    #(1, 100.0, 1.0, 4500, 3375),
    #(1, 1000.0, 1.0, 4500, 2700),
    #(1, 0.0, 1.5, 4500, 6750),
    #(1, 0.0, 0.5, 4500, 2250),
    #(1, 0.0, 3.0, 4500, 9000),
    #(1, 0.0, 0.0, 4500, 0),
    #(50, 0.0, 1.0, 4500, 4500),
    // Level 50 tells the readings of the client's branch apart: with the rating itself compared
    // with 25 (the decompile's reading, a guess in `player_control.length_factor`), k = 0.005 and
    // p = 0.12 at rating 24, 11.2491 at 25 and 7.6759 at 100; with k x R compared with 25 the
    // same ratings give 0.12, 0.125 and 0.5, so the lengths 4495, 4494 and 4478.
    #(50, 24.0, 1.0, 4500, 4495),
    #(50, 25.0, 1.0, 4500, 3994),
    #(50, 100.0, 1.0, 4500, 4155),
  ]
  list.each(table, fn(row) {
    let #(level, resilience, modifier, duration_ms, length_ms) = row
    let properties =
      properties_support.listing(level:, listed: [
        #(64, resilience),
        #(165, modifier),
      ])
    let landed =
      player_control.proposed(
        told: [stun_tell(duration_ms)],
        properties:,
        level:,
        now_ms: 10_000,
      )
    assert list.map(landed, fn(one: ControlLanded) { one.ends_at_ms })
      == [lasts.EndsAtMs(ms: 10_000 + length_ms)]
      as "level, resilience, modifier and durationTime give this length"
  })
  // A row whose dataBits02 has flag 2 keeps its full 4,500 ms under 1,000 CC Resilience, which
  // scales the same row without the flag to 2,700 ms.
  let resilient =
    properties_support.listing(level: 1, listed: [#(64, 1000.0), #(165, 1.0)])
  let landed =
    player_control.proposed(
      told: [ControlTell(..stun_tell(4500), keeps_full_length: True)],
      properties: resilient,
      level: 1,
      now_ms: 10_000,
    )
  assert list.map(landed, fn(one: ControlLanded) { one.ends_at_ms })
    == [lasts.EndsAtMs(ms: 14_500)]
    as "flag 2 of dataBits02 keeps the full durationTime whatever the resilience"
}

pub fn a_player_that_dies_holding_a_state_clears_it_with_no_0x880_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = holding_both()
  let #(state, effects) = player_control.died(state:)
  assert effects
    == [
      player_control.CancelTimer(timer: player_control.timer_of(number: 1)),
      player_control.CancelTimer(timer: player_control.timer_of(number: 2)),
    ]
    as "each control's timer is cancelled and no 0x880 or viewers' news is made: the client clears a dead unit's states"
  assert player_control.states(state:) == [] as "no state is held"
  assert player_control.left(state:) == []
    as "and no timer is left to cancel at a leave"
}

pub fn a_state_the_creature_never_listed_ends_at_once_on_unlisted_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = holding_both()
  let #(state, effects) =
    player_control.unlisted(state:, instance_ids: [knockdown_id])
  assert effects
    == [
      player_control.CancelTimer(timer: player_control.timer_of(number: 2)),
      player_control.OwnEnded(
        state: Knockdown,
        cast_id:,
        instance_id: knockdown_id,
      ),
      player_control.ToViewers(news: unit_news.CrowdControlEnded(
        state: Knockdown,
        cast_id:,
        instance_id: knockdown_id,
      )),
    ]
    as "the Knockdown the creature never listed ends now: its timer is cancelled and its 0x880 and the viewers' news are made"
  assert player_control.states(state:) == [Stun]
    as "the Stun, which the creature's go listed, is held"
  let #(same, none) = player_control.unlisted(state:, instance_ids: [99_999])
  assert none == [] && same == state as "an id no control has changes nothing"
  let #(_, late) =
    player_control.fired(state:, timer: player_control.timer_of(number: 2))
  assert late == []
    as "the timer of a control that ended fires and changes nothing"
}

pub fn two_states_of_the_same_kind_from_two_creatures_each_end_by_their_own_instance_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = stun_tell(4500)
  // The unit 8 told its first state: instance id 8 x 4096 + 1.
  let second =
    ControlTell(
      ..stun_tell(4500),
      instance_id: crowd_control.instance_id(caster_unit_id: 8, count: 1),
    )
  let #(state, _) =
    player_control.hold(
      state: player_control.new(),
      cast_id:,
      landed: player_control.proposed(
        told: [first],
        properties: plain(),
        level: 1,
        now_ms: 10_000,
      ),
    )
  let #(state, _) =
    player_control.hold(
      state:,
      cast_id: 2_147_500_200,
      landed: player_control.proposed(
        told: [second],
        properties: plain(),
        level: 1,
        now_ms: 10_500,
      ),
    )
  assert player_control.states(state:) == [Stun, Stun] as "both Stuns are held"
  let #(state, effects) =
    player_control.unlisted(state:, instance_ids: [second.instance_id])
  assert effects
    == [
      player_control.CancelTimer(timer: player_control.timer_of(number: 2)),
      player_control.OwnEnded(
        state: Stun,
        cast_id: 2_147_500_200,
        instance_id: second.instance_id,
      ),
      player_control.ToViewers(news: unit_news.CrowdControlEnded(
        state: Stun,
        cast_id: 2_147_500_200,
        instance_id: second.instance_id,
      )),
    ]
    as "the 0x880 names the second creature's instance and its cast"
  assert player_control.states(state:) == [Stun]
    as "the first creature's Stun is held still"
  let #(state, ended) =
    player_control.fired(state:, timer: player_control.timer_of(number: 1))
  assert ended
    == [
      player_control.OwnEnded(state: Stun, cast_id:, instance_id: stun_id),
      player_control.ToViewers(news: unit_news.CrowdControlEnded(
        state: Stun,
        cast_id:,
        instance_id: stun_id,
      )),
    ]
    as "the first Stun ends at its own timer with its own instance id"
  assert player_control.states(state:) == [] as "none is held"
}

pub fn a_dead_player_takes_no_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let landed =
    player_control.proposed(
      told: [stun_tell(4500)],
      properties: plain(),
      level: 1,
      now_ms: 10_000,
    )
  assert list.length(landed) == 1
    as "the rule offers the Stun to the dead player's strike"
  let #(life, effects) =
    player_life_support.struck_carrying(
      life: player_life_support.dead(),
      offence: player_life_support.without_blows(),
      states: landed,
      cast_id:,
    )
  assert player_life.state(life:) == player_life.Dead
    as "the player is dead still"
  assert effects
    == [
      player_life.Answer(
        unit_id: 7,
        life: 3,
        spell4_id: spawn_support.beast_attack().spell4_id,
        answered: strike_tell.Answered(
          key: strike_tell.Key(
            cast_id:,
            occasion: strike_tell.AtGo(phase: 0),
            unit_id: player_life_support.own_unit,
          ),
          outcome: Refused(why: strike_tell.Dead),
        ),
      ),
    ]
    as "a dead player refuses the strike: no StatesLanded, so no state is held, and the answer lists none"
  assert player_control.states(state: player_control.new()) == []
    as "the rule holds none"
}

pub fn a_strike_with_states_and_no_blows_runs_no_hit_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  let landed =
    player_control.proposed(
      told: [stun_tell(4500)],
      properties: plain(),
      level: 1,
      now_ms: 10_000,
    )
  let #(life, effects) =
    player_life_support.struck_carrying(
      life: player_life_support.alive(),
      offence: player_life_support.without_blows(),
      states: landed,
      cast_id:,
    )
  assert list.length(effects) == 2
    as "only the states and the answer come out: no health, shield, combat or blow news"
  assert !player_life.in_combat(life:)
    as "the creature is not put on the player's fight list"
}
