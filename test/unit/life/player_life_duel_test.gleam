//// A duel on a player's life (`genesis_prime/unit/life/player_life`): the opponent's blows,
//// the yield and the combat flag, as the pure rule it is. Expected values come from these
//// places.
//// - The hit rule is a creature's strike's (`genesis_prime/shared/combat/hit`): the deflect
////   and crit rolls, the absorb pools first, then the shield's 0.625 share
////   (`player.level1_gear_properties`), then health. A player's rolls come with its strike,
////   since the striker's connection draws them.
//// - A duel ends at 1 health, this server's marked guess: no client text or table says
////   whether it ends there or by a death.
//// - Duellists count as in combat (0x89a), a marked guess; health does not come back in
////   combat, as in a creature's fight.
//// - The answer goes before the yield, a server choice, so the blow is listed in its go.

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/combat/hit.{type Defence, type Rolls, Defence, Rolls}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties.{Source}
import genesis_prime/unit/life/player_life.{
  type Effect, type Life, OwnCombatState, ToClient, ToViewers,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import support/strike_record_support
import tools/owned_test
import unit/life/player_life_support as support

/// The opponent's unit.
const foe = 9

/// A player of 736 health and 450 shield, alive.
fn player(health health: Int) -> Life {
  player_life.entering(
    saved: Some(health),
    max_health: 736,
    shield: 450,
    regeneration: support.regeneration,
    place: support.place(),
  ).0
}

fn duelling(life life: Life) -> Life {
  player_life.duel_started(life:, opponent: foe).0
}

/// A shield of 0.625 and a deflect chance of 0.5, so a roll decides each way.
fn defence() -> Defence {
  Defence(..hit.unprotected, shield_mitigation_max: 0.625, deflect_chance: 0.5)
}

fn plain() -> Rolls {
  strike_record_support.every_roll(0.9)
}

/// A Magic blow of `damage` with a crit chance of 0.5 from the opponent, on its `rolls`,
/// against `defence`, while the struck unit's own draw is `own`.
fn struck_by_the_foe(
  life life: Life,
  defence defence: Defence,
  damage damage: Int,
  rolls rolls: Rolls,
  own own: Rolls,
) -> #(Life, List(Effect)) {
  player_life.struck(
    life:,
    defence:,
    strike: support.foe_strike(
      from: map_support.address(number: 3),
      striker: foe,
      rolls:,
      offence: support.offence_of(damage:, damage_type: 3, crit_chance: 0.5),
      cast_id: 1,
    ),
    states: [],
    rolls: own,
    place: support.place(),
  )
}

fn struck_by_the_beast(
  life life: Life,
  damage damage: Int,
  rolls rolls: Rolls,
) -> #(Life, List(Effect)) {
  player_life.struck(
    life:,
    defence: defence(),
    strike: strike_tell.Strike(
      key: strike_tell.Key(
        cast_id: 1,
        occasion: strike_tell.AtGo(phase: 0),
        unit_id: support.own_unit,
      ),
      from: support.beast(),
      striker: strike_tell.CreatureStriker(
        unit_id: 7,
        spell4_id: id.Spell4Id(1),
      ),
      offence: support.offence_of(damage:, damage_type: 3, crit_chance: 0.5),
      controls: [],
      gates: [],
      stack: None,
    ),
    states: [],
    rolls:,
    place: support.place(),
  )
}

/// The writes of an effect list to the player's client and to its viewers, in order.
fn written(effects effects: List(Effect)) -> List(Effect) {
  list.filter(effects, fn(effect) {
    case effect {
      ToClient(..) | ToViewers(..) -> True
      _ -> False
    }
  })
}

/// What the effects answer, to a creature or to the opponent.
fn outcomes(effects effects: List(Effect)) -> List(strike_tell.Outcome) {
  list.filter_map(effects, fn(effect) {
    case effect {
      player_life.Answer(answered:, ..) -> Ok(answered.outcome)
      player_life.AnswerFoe(answered:, ..) -> Ok(answered.outcome)
      _ -> Error(Nil)
    }
  })
}

pub fn a_players_blow_uses_the_strikers_rolls_test() -> Nil {
  use <- owned_test.run(5000)
  let #(life, _) =
    player_life.absorb_started(
      life: duelling(player(health: 736)),
      source: Source(cast_id: 2, effect_id: Spell4EffectsId(178_144)),
      amount: 45,
      mask: 7,
    )
  list.each(
    [
      // 100 - 45 absorbed = 55, the shield's round(55 x 0.625) = 34, health 21.
      #(plain(), 715, 416, "a plain blow through the absorb and the shield"),
      // 150 - 45 = 105, the shield's round(65.625) = 66, health 39.
      #(Rolls(..plain(), crit: 0.0), 697, 384, "a critical blow"),
      #(Rolls(..plain(), deflect: 0.0), 736, 450, "a deflect"),
    ],
    fn(row) {
      let #(rolls, health, shield, why) = row
      let other = case rolls == plain() {
        True -> strike_record_support.every_roll(0.0)
        False -> plain()
      }
      let #(by_foe, told) =
        struck_by_the_foe(
          life:,
          defence: defence(),
          damage: 100,
          rolls:,
          own: other,
        )
      let #(by_beast, creature_told) =
        struck_by_the_beast(life:, damage: 100, rolls:)
      assert player_life.health(by_foe) == health
        && player_life.shield(by_foe) == shield
        as why
      assert player_life.vitals(by_foe) == player_life.vitals(by_beast) as why
      assert written(told) == written(creature_told) as why
      assert outcomes(told) != [] && outcomes(told) == outcomes(creature_told)
        as why
    },
  )
}

pub fn the_opponents_last_blow_answers_then_yields_once_test() -> Nil {
  use <- owned_test.run(5000)
  let low = duelling(player(health: 50))
  let shield_gone = Defence(..defence(), shield_mitigation_max: 0.0)
  let blow = fn(life, defence, damage) {
    struck_by_the_foe(life:, defence:, damage:, rolls: plain(), own: plain())
  }
  let #(yielded, effects) = blow(low, shield_gone, 80)
  assert player_life.health(yielded) == 1
  assert player_life.state(yielded) == player_life.Alive
  let order =
    list.filter_map(effects, fn(effect) {
      case effect {
        player_life.AnswerFoe(to:, answered:) -> {
          let assert strike_tell.Landed(descriptions: [description], ..) =
            answered.outcome
          assert to == map_support.address(number: 3)
          assert description.damage.health_damage_with_overkill == 80
            && description.damage.killed == 0
            && description.damage.overkill == 0
          Ok("answer")
        }
        player_life.Yield -> Ok("yield")
        _ -> Error(Nil)
      }
    })
  assert order == ["answer", "yield"]

  let #(after, next) = blow(yielded, shield_gone, 80)
  assert player_life.health(after) == 1
  assert outcomes(next) == [strike_tell.Refused(why: strike_tell.NotDueling)]
    as "the next blow is refused"
  assert !list.contains(next, player_life.Yield)

  let #(killed, _) =
    struck_by_the_beast(life: yielded, damage: 800, rolls: plain())
  assert player_life.state(killed) == player_life.Dead
    as "a creature's blow has no floor"

  // The shield takes the whole blow of a player at 1 health: the duel goes on.
  let at_one = duelling(player(health: 1))
  let whole = Defence(..defence(), shield_mitigation_max: 1.0)
  let #(_, shielded) = blow(at_one, whole, 80)
  assert !list.contains(shielded, player_life.Yield)
    as "a blow the shield takes does not win"
  let #(_, reaching) = blow(at_one, shield_gone, 80)
  assert list.contains(reaching, player_life.Yield)
    as "the first blow that reaches the health of a player at 1 wins"

  let #(out_of_duel, refused) = blow(player(health: 50), shield_gone, 80)
  assert player_life.health(out_of_duel) == 50
  assert outcomes(refused) == [strike_tell.Refused(why: strike_tell.NotDueling)]
    as "no duel, no blow"
}

/// The 0x89a the effects write to the player and tell its viewers, and whether combat was
/// left.
fn combat(effects effects: List(Effect)) -> List(Effect) {
  list.filter(effects, fn(effect) {
    case effect {
      ToClient(OwnCombatState(..))
      | ToViewers(unit_news.CombatState(..))
      | player_life.CombatLeft -> True
      _ -> False
    }
  })
}

fn flag(on on: Bool) -> List(Effect) {
  [
    ToClient(OwnCombatState(in_combat: on)),
    ToViewers(unit_news.CombatState(in_combat: on)),
  ]
}

pub fn a_duel_holds_both_in_combat_test() -> Nil {
  use <- owned_test.run(5000)
  let hurt = player(health: 500)
  let #(life, started) = player_life.duel_started(life: hurt, opponent: foe)
  assert combat(started) == flag(on: True)
  assert player_life.in_combat(life:)

  // No health comes back in a duel: a blow starts the shield's timer alone, as in a fight.
  let #(_, blows) =
    struck_by_the_foe(
      life:,
      defence: defence(),
      damage: 10,
      rolls: plain(),
      own: plain(),
    )
  let #(_, fight) =
    player_life.threatened(
      life: hurt,
      unit_id: 7,
      creature_life: 3,
      gone: set.new(),
    )
    |> fn(threatened) {
      struck_by_the_beast(life: threatened.0, damage: 10, rolls: plain())
    }
  assert support.timers(blows) == support.timers(fight)

  let #(over, ended) = player_life.duel_ended(life:)
  assert combat(ended) == list.append(flag(on: False), [player_life.CombatLeft])
  assert !player_life.in_combat(over)

  // A creature that still fights keeps the flag on at the end of the duel.
  let #(fighting, _) =
    player_life.threatened(life:, unit_id: 7, creature_life: 3, gone: set.new())
  let #(still, ended) = player_life.duel_ended(life: fighting)
  assert combat(ended) == []
  assert player_life.in_combat(still)
  // And the duel keeps it on when the creature lets go.
  let #(_, released) = player_life.released(life: fighting, unit_id: 7)
  assert combat(released) == []

  // A creature that joins a duellist writes no second flag.
  let #(_, joined) =
    player_life.threatened(life:, unit_id: 7, creature_life: 3, gone: set.new())
  assert combat(joined) == []

  // A creature kills a duellist: one 0x89a off, and the duel's end writes none.
  let #(dead, died) =
    struck_by_the_beast(life: fighting, damage: 2000, rolls: plain())
  assert combat(died) == list.append(flag(on: False), [player_life.CombatLeft])
  let #(_, ended) = player_life.duel_ended(life: dead)
  assert combat(ended) == []
}

pub fn an_extra_hit_that_brings_a_duel_opponent_to_one_health_wins_the_duel_test() -> Nil {
  use <- owned_test.run(5000)
  // The pool takes the whole main hit of 100 and is used up, so only the extra hit of 30
  // reaches the 20 health left: it stops at 1, and that wins the duel.
  let #(pooled, _) =
    player_life.absorb_started(
      life: duelling(player(health: 20)),
      source: Source(cast_id: 2, effect_id: Spell4EffectsId(178_144)),
      amount: 100,
      mask: 7,
    )
  let #(yielded, effects) =
    player_life.struck(
      life: pooled,
      defence: hit.unprotected,
      strike: support.foe_strike(
        from: map_support.address(number: 3),
        striker: foe,
        rolls: Rolls(..plain(), multi: 0.0),
        offence: hit.Offence(
          ..support.offence_of(damage: 100, damage_type: 3, crit_chance: 0.0),
          multi_chance: 0.5,
          multi_size: 0.3,
        ),
        cast_id: 1,
      ),
      states: [],
      rolls: plain(),
      place: support.place(),
    )
  assert player_life.health(yielded) == 1
  assert list.contains(effects, player_life.Yield)
    as "the health the extra hit took counts as the opponent's blow"
}
