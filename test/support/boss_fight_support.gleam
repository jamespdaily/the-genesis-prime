//// A boss's fight driven through its rule alone (`creature_fight.step`): the test's clock
//// fires each timer when it is due and answers each strike at once, unless it says otherwise.
//// The boss stands at the origin of World 3460 and player 1 comes to 4 m ahead of it, toward
//// -z. `boss_child_cast_test` and `creature_field_test` share it.

import genesis_prime/data/message/spell_go.{type SpellGo}
import genesis_prime/data/message/spell_started.{type SpellStarted}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/boss_ability.{type Row, Auto, Row, Special}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/creature/creature_fight
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import map/map_support
import shared/creature/spawn_support
import support/character_tables
import support/place_support

/// A boss's fight as its rule alone runs it: the players, the clock, the armed timers and
/// each effect with its time.
pub type Fight {
  Fight(
    state: creature_fight.State,
    fighter: creature_fight.Fighter,
    players: Dict(Int, UnitAddress),
    now_ms: Int,
    timers: List(#(Int, Int, creature_fight.Timer)),
    armed: Int,
    /// The strikes left unanswered, by the unit struck and the Spell4.
    silent: List(#(Int, Int)),
    /// The strikes answered as of a dead player, by the unit struck and the Spell4.
    dead: List(#(Int, Int)),
    log: List(#(Int, creature_fight.Effect)),
  )
}

/// The unit id of the boss in these fights.
pub const boss_unit = 7

/// A special of a boss's kit that is due as the fight starts.
pub fn kit_special(creature_id: Int, spell4_id: Int, order_index: Int) -> Row {
  let slot =
    Special(
      first_ms: 0,
      every_ms: 600_000,
      health_above: 0,
      health_at_most: 100,
    )
  Row(creature_id:, spell4_id:, slot:, order_index:)
}

pub fn kit_auto(creature_id: Int, spell4_id: Int, order_index: Int) -> Row {
  Row(creature_id:, spell4_id:, slot: Auto, order_index:)
}

/// The boss of these rows as the load starts it over the client's committed rows, standing at
/// the origin of World 3460.
pub fn boss_of(rows rows: List(Row)) -> creature_spawn.Spawn {
  spawn_support.boss_started(tables: character_tables.content_tables(), rows:)
}

pub fn fighter_of(spawn spawn: creature_spawn.Spawn) -> creature_fight.Fighter {
  let combat = spawn.combat
  creature_fight.Fighter(
    unit_id: boss_unit,
    address: step.Creature(
      map: MapId(world_id: 3460, instance: 0),
      incarnation: 1,
      unit_id: boss_unit,
      life: 1,
    ),
    can_move: True,
    home: spawn.place,
    attack: combat.attack,
    alternates: combat.alternates,
    interval_ms: 1500,
    numbers: spawn_support.numbers,
    still: True,
    attack_refused: False,
    holds_a_state: False,
    guard_casts: [],
    hit_radius: combat.hit_radius,
    specials: combat.specials,
    health: 100,
    max_health: 100,
    turn_held: False,
    fights: True,
    patrols: False,
    keeps_hits: False,
    ground: None,
  )
}

pub fn at(x x: Float, z z: Float) -> Place {
  place_support.at(
    world_id: 3460,
    world_zone_id: spawn_support.warfare_woods,
    x:,
    y: 0.0,
    z:,
  )
}

/// `k` times `step` for each `k` from `from` to `to`.
pub fn steps(from from: Int, to to: Int, step step: Int) -> List(Int) {
  int.range(from:, to: to + 1, with: [], run: fn(all, k) { [k * step, ..all] })
  |> list.reverse
}

pub fn unit_of(player: Int) -> Int {
  player * 10
}

/// The boss of `rows` as its first player, 1, comes to 4 m ahead of it at 0 ms.
pub fn fought(rows rows: List(Row)) -> Fight {
  fought_by(spawn: boss_of(rows:))
}

/// The fight of this boss with player 1, who has just approached it.
pub fn fought_by(spawn spawn: creature_spawn.Spawn) -> Fight {
  let address = map_support.address(number: 1)
  let fight =
    Fight(
      state: creature_fight.new(home: spawn.place),
      fighter: fighter_of(spawn:),
      players: dict.from_list([#(1, address)]),
      now_ms: 0,
      timers: [],
      armed: 0,
      silent: [],
      dead: [],
      log: [],
    )
  told(
    fight:,
    input: creature_fight.Approached(member: step.RingMember(
      by: address,
      unit_id: unit_of(1),
      place: at(0.0, -4.0),
      seq: 1,
      hit_radius: place_support.player_hit_radius,
    )),
  )
}

/// Another player joins the fight at `place`, by a strike of little threat.
pub fn joined(
  fight fight: Fight,
  player player: Int,
  place place: Place,
) -> Fight {
  let address = map_support.address(number: player)
  let fight =
    Fight(..fight, players: dict.insert(fight.players, player, address))
  told(
    fight:,
    input: creature_fight.StruckBy(
      by: address,
      unit_id: unit_of(player),
      group_id: 0,
      place:,
      seq: 1,
      hit_radius: place_support.player_hit_radius,
      striker_dead: False,
      threat: 0.1,
    ),
  )
}

/// The boss leaves the player's sight: the player is no viewer any more.
pub fn left(fight fight: Fight, player player: Int) -> Fight {
  let assert Ok(address) = dict.get(fight.players, player) as "a player"
  told(
    fight: Fight(..fight, players: dict.delete(fight.players, player)),
    input: creature_fight.Unseen(by: address),
  )
}

pub fn moved(
  fight fight: Fight,
  player player: Int,
  place place: Place,
) -> Fight {
  let assert Ok(address) = dict.get(fight.players, player) as "a player"
  told(
    fight:,
    input: creature_fight.TargetMoved(
      by: address,
      place:,
      seq: fight.now_ms + 2,
      hit_radius: place_support.player_hit_radius,
    ),
  )
}

/// One input at the fight's time: its effects are logged, its timers armed and cancelled, and
/// each strike answered.
pub fn told(fight fight: Fight, input input: creature_fight.Input) -> Fight {
  let #(state, effects) =
    creature_fight.step(
      state: fight.state,
      fighter: fight.fighter,
      viewers: set.from_list(dict.values(fight.players)),
      alive: True,
      input:,
      now_ms: fight.now_ms,
    )
  let fight =
    list.fold(effects, Fight(..fight, state:), fn(fight, effect) {
      let fight =
        Fight(..fight, log: list.append(fight.log, [#(fight.now_ms, effect)]))
      case effect {
        creature_fight.StartTimer(timer:, after_ms:) ->
          Fight(..fight, armed: fight.armed + 1, timers: [
            #(fight.now_ms + after_ms, fight.armed, timer),
            ..fight.timers
          ])
        creature_fight.CancelTimer(timer:) ->
          Fight(
            ..fight,
            timers: list.filter(fight.timers, fn(armed) { armed.2 != timer }),
          )
        _ -> fight
      }
    })
  list.fold(effects, fight, answered)
}

pub fn answered(fight: Fight, effect: creature_fight.Effect) -> Fight {
  case effect {
    creature_fight.ToPlayer(told: strike_tell.Attacks(tell: strike), ..) -> {
      let named = #(strike.key.unit_id, spell_of(tell: strike))
      let answer = fn(outcome) {
        told(
          fight:,
          input: creature_fight.StrikeAnswered(strike_tell.Answered(
            key: strike.key,
            outcome:,
          )),
        )
      }
      case
        list.contains(fight.silent, named),
        list.contains(fight.dead, named)
      {
        True, _ -> fight
        False, True -> answer(strike_tell.Refused(why: strike_tell.Dead))
        False, False ->
          answer(strike_tell.Landed(
            descriptions: [],
            controls: [],
            armor_removed: 0,
            gates_passed: [],
            stack: None,
          ))
      }
    }
    _ -> fight
  }
}

/// The fight run to `until_ms`, each timer fired as it falls due.
pub fn run(fight fight: Fight, until_ms until_ms: Int) -> Fight {
  let due =
    list.filter(fight.timers, fn(armed) { armed.0 <= until_ms })
    |> list.sort(fn(first, second) {
      case int.compare(first.0, second.0) {
        order if first.0 != second.0 -> order
        _ -> int.compare(first.1, second.1)
      }
    })
  case due {
    [] -> Fight(..fight, now_ms: until_ms)
    [#(due_ms, order, timer), ..] -> {
      let fight =
        Fight(
          ..fight,
          now_ms: due_ms,
          timers: list.filter(fight.timers, fn(armed) { armed.1 != order }),
        )
      run(
        fight: told(fight:, input: creature_fight.TimerFired(timer:)),
        until_ms:,
      )
    }
  }
}

pub fn news(fight: Fight) -> List(#(Int, unit_news.News)) {
  list.filter_map(fight.log, fn(logged) {
    case logged.1 {
      creature_fight.ToViewers(news:) -> Ok(#(logged.0, news))
      _ -> Error(Nil)
    }
  })
}

/// Each cast of `spell4_id` started, with its time.
pub fn casts(fight: Fight, spell4_id: Int) -> List(#(Int, SpellStarted)) {
  list.filter_map(news(fight), fn(said) {
    case said.1 {
      unit_news.CastStarted(start:) if start.spell4_id == spell4_id ->
        Ok(#(said.0, start))
      _ -> Error(Nil)
    }
  })
}

pub fn cast_times(fight: Fight, spell4_id: Int) -> List(Int) {
  list.map(casts(fight, spell4_id), fn(cast) { cast.0 })
}

pub fn one_cast(fight: Fight, spell4_id: Int) -> SpellStarted {
  let assert [#(_, start)] = casts(fight, spell4_id) as "one cast of it"
  start
}

/// The 0x7f4s of a cast, with their times.
pub fn went(fight: Fight, cast_id: Int) -> List(#(Int, SpellGo)) {
  list.filter_map(news(fight), fn(said) {
    case said.1 {
      unit_news.CastWent(go:) if go.cast_id == cast_id -> Ok(#(said.0, go))
      _ -> Error(Nil)
    }
  })
}

pub fn went_phases(fight: Fight, cast_id: Int) -> List(#(Int, Int)) {
  list.map(went(fight, cast_id), fn(go) { #(go.0, { go.1 }.phase) })
}

pub fn finished(fight: Fight, cast_id: Int) -> List(Int) {
  list.filter_map(news(fight), fn(said) {
    case said.1 {
      unit_news.CastFinished(cast_id: ended) if ended == cast_id -> Ok(said.0)
      _ -> Error(Nil)
    }
  })
}

pub fn interrupted(fight: Fight, cast_id: Int) -> List(Int) {
  list.filter_map(news(fight), fn(said) {
    case said.1 {
      unit_news.CastInterrupted(cast_id: ended) if ended == cast_id -> Ok(said.0)
      _ -> Error(Nil)
    }
  })
}

/// Each strike the boss told a player, with its time.
pub fn tells(fight: Fight) -> List(#(Int, strike_tell.Tell)) {
  list.filter_map(fight.log, fn(logged) {
    case logged.1 {
      creature_fight.ToPlayer(told: strike_tell.Attacks(tell:), ..) ->
        Ok(#(logged.0, tell))
      _ -> Error(Nil)
    }
  })
}

/// The Spell4 of the attack a creature's strike is of.
pub fn spell_of(tell tell: strike_tell.Tell) -> Int {
  let assert strike_tell.CreatureStriker(spell4_id:, ..) = tell.striker
    as "a creature strikes"
  spell4_id.value
}

/// Each strike of `spell4_id`: its time, the unit struck, the rows of its blows and the rows of
/// its states.
pub fn strikes(
  fight: Fight,
  spell4_id: Int,
) -> List(#(Int, Int, List(Int), List(Int))) {
  tells(fight)
  |> list.filter(fn(told) { spell_of(tell: told.1) == spell4_id })
  |> list.map(fn(told) {
    let #(at_ms, strike) = told
    #(
      at_ms,
      strike.key.unit_id,
      list.map(strike.offence.blows, fn(blow) { blow.spell4_effects_id }),
      list.map(strike.controls, fn(control) { control.effect_id }),
    )
  })
}

/// The units `spell4_id` struck, with the time of each strike.
pub fn struck(fight: Fight, spell4_id: Int) -> List(#(Int, Int)) {
  list.map(strikes(fight, spell4_id), fn(strike) { #(strike.0, strike.1) })
}

/// The fight as a state takes hold of the boss.
pub fn controlled(fight: Fight) -> Fight {
  let fighter =
    creature_fight.Fighter(
      ..fight.fighter,
      holds_a_state: True,
      attack_refused: True,
      turn_held: True,
    )
  told(fight: Fight(..fight, fighter:), input: creature_fight.Controlled)
}
