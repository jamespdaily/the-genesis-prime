//// One bot's step (genesis_prime/unit/summon/bot_step): where it goes and when it attacks.
//// Each attack is the plan of the client's summon row: the range and the cast time are the
//// attack spell's columns, the period is the one the summon's tooltip names (texts 390382
//// Artillerybot, 390920 Repairbot, 390229 Diminisherbot). The distances of the follow are
//// guesses after bezgelor.

import genesis_prime/data/table/id.{
  Creature2Id, Spell4BaseId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{TimerId}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/spell/spell_plan.{type BotAttack}
import genesis_prime/shared/spell/summon
import genesis_prime/unit/summon/bot_step.{
  type Effect, type Target, CastStarted, Creature, NotACreature, Placed, Ran,
  Seen, Struck,
}
import genesis_prime/unit/summon/summoned_unit
import gleam/float
import gleam/list
import gleam/option.{type Option, None}
import support/place_support
import support/spell_tables
import tools/owned_test

const artillery = 42_814

const repair = 42_810

const bruiser = 42_894

const diminisher = 42_833

fn here(x x: Float, z z: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: 1, x:, y: 0.0, z:)
}

/// The attack the plan of the client's summon spell holds for its bot.
fn attack_of(spell4_id: Int) -> Option(BotAttack) {
  let assert [bot, ..] =
    list.filter_map(spell_tables.client_spell(spell4_id).effects, fn(planned) {
      spell_plan.as_summon(planned.kind)
    })
    as "the summon spell's plan holds a bot row"
  bot.attack
}

/// A creature that fights the owner, at this place.
fn foe(at place: Place) -> Target {
  Creature(
    unit_id: 50,
    life: 1,
    place:,
    hit_radius: 0.5,
    alive: True,
    fighting: True,
  )
}

fn step(
  bot bot: bot_step.Bot,
  attack attack: Option(BotAttack),
  owner owner: Place,
  target target: Result(Target, Nil),
  at now_ms: Int,
) -> #(bot_step.Bot, List(Effect)) {
  bot_step.step(
    bot:,
    attack:,
    seen: Seen(owner:, speed: 8.0, target:, cast_id: 900, now_ms:),
  )
}

fn runs(effects: List(Effect)) -> List(creature_path.Path) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Ran(path:) -> Ok(path)
      _ -> Error(Nil)
    }
  })
}

fn started(effects: List(Effect)) -> List(#(Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      CastStarted(cast_id:, unit_id:) -> Ok(#(cast_id, unit_id))
      _ -> Error(Nil)
    }
  })
}

fn struck(effects: List(Effect)) -> List(#(Int, Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Struck(cast_id:, unit_id:, life:) -> Ok(#(cast_id, unit_id, life))
      _ -> Error(Nil)
    }
  })
}

fn near(first: Float, second: Float) -> Bool {
  float.loosely_equals(first, second, tolerating: 0.01)
}

pub fn a_bot_runs_its_owners_trail_and_stops_short_test() -> Nil {
  use <- owned_test.run(5000)
  let bot = bot_step.new(place: here(0.0, 0.0))
  let #(bot, _) =
    step(bot:, attack: None, owner: here(4.0, 0.0), target: Error(Nil), at: 0)
  let #(_, effects) =
    step(bot:, attack: None, owner: here(4.0, 4.0), target: Error(Nil), at: 100)
  let assert [path] = runs(effects) as "the owner is beyond 5 m"
  let end = creature_path.end(path)
  assert near(start_place.x(end), 4.0) && near(start_place.z(end), 1.5)
    as "it stops 2.5 m short of its owner"
  let taken_ms = creature_path.arrives_ms(path:, now_ms: 100) - 100
  assert taken_ms >= 686 && taken_ms <= 689
    as "5.5 m at 8 m/s: it runs the corner its owner turned, not the straight line"
}

pub fn a_bot_whose_owner_stays_near_sends_no_path_test() -> Nil {
  use <- owned_test.run(5000)
  let bot = bot_step.new(place: here(0.0, 0.0))
  let #(bot, first) =
    step(bot:, attack: None, owner: here(4.9, 0.0), target: Error(Nil), at: 0)
  let #(_, second) =
    step(bot:, attack: None, owner: here(0.0, 4.9), target: Error(Nil), at: 500)
  assert runs(list.append(first, second)) == []
  let #(_, far) =
    step(bot:, attack: None, owner: here(9.0, 0.0), target: Error(Nil), at: 900)
  assert list.length(runs(far)) == 1 as "past 5 m it does run"
}

pub fn a_bot_too_far_behind_or_whose_owner_jumped_is_placed_beside_them_test() -> Nil {
  use <- owned_test.run(5000)
  let bot = bot_step.new(place: here(0.0, 0.0))
  let beside = fn(effects, owner) {
    let assert [place] =
      list.filter_map(effects, fn(effect) {
        case effect {
          Placed(place:) -> Ok(place)
          _ -> Error(Nil)
        }
      })
      as "the bot is placed"
    assert creature_path.distance(from: place, to: owner) <=. 2.51
  }
  let #(_, far) =
    step(bot:, attack: None, owner: here(41.0, 0.0), target: Error(Nil), at: 0)
  beside(far, here(41.0, 0.0))
  let #(_, jumped) = bot_step.beside(bot:, owner: here(10.0, 0.0))
  beside(jumped, here(10.0, 0.0))
}

pub fn a_bot_attacks_only_the_held_target_that_already_fights_its_owner_test() -> Nil {
  use <- owned_test.run(10_000)
  let attack = attack_of(artillery)
  let creature = fn(alive, fighting) {
    Creature(
      unit_id: 50,
      life: 1,
      place: here(3.0, 0.0),
      hit_radius: 0.5,
      alive:,
      fighting:,
    )
  }
  list.each(
    [
      #("no target", Error(Nil), []),
      #("a player", Ok(NotACreature(unit_id: 50)), []),
      #("a dead creature", Ok(creature(False, True)), []),
      #("a creature not in fighters", Ok(creature(True, False)), []),
      #("a creature that fights the owner", Ok(creature(True, True)), [
        #(900, 50),
      ]),
    ],
    fn(row) {
      let #(name, target, expected) = row
      let #(_, effects) =
        step(
          bot: bot_step.new(place: here(0.0, 0.0)),
          attack:,
          owner: here(1.0, 0.0),
          target:,
          at: 10_000,
        )
      assert started(effects) == expected as name
    },
  )
}

pub fn a_bot_out_of_range_closes_in_first_test() -> Nil {
  use <- owned_test.run(10_000)
  let at = here(20.0, 0.0)
  let bot = bot_step.new(place: here(0.0, 0.0))
  let #(_, short) =
    step(
      bot:,
      attack: attack_of(diminisher),
      owner: here(1.0, 0.0),
      target: Ok(foe(at:)),
      at: 10_000,
    )
  assert started(short) == [] as "Spell4 34429 reaches 6 m"
  let assert [path] = runs(short)
  assert creature_path.distance(from: creature_path.end(path), to: at) <=. 6.5
  let #(_, long) =
    step(
      bot:,
      attack: attack_of(artillery),
      owner: here(1.0, 0.0),
      target: Ok(foe(at:)),
      at: 10_000,
    )
  assert started(long) == [#(900, 50)]
    as "Spell4 34521 reaches 30 m and fires where it stands"
  assert runs(long) == []
}

pub fn a_bot_attacks_at_the_period_its_tooltip_names_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([#(artillery, 2000), #(diminisher, 2000), #(repair, 3000)], fn(row) {
    let #(spell4_id, period) = row
    let attack = attack_of(spell4_id)
    let owner = here(1.0, 0.0)
    let target = Ok(foe(at: here(2.0, 0.0)))
    let bot = bot_step.new(place: here(0.0, 0.0))
    let #(bot, first) = step(bot:, attack:, owner:, target:, at: 10_000)
    assert started(first) == [#(900, 50)]
    let #(bot, early) = step(bot:, attack:, owner:, target:, at: 10_499)
    assert struck(early) == []
    let #(bot, go) = step(bot:, attack:, owner:, target:, at: 10_500)
    assert struck(go) == [#(900, 50, 1)] as "the attack's cast time is 500 ms"
    let #(bot, waiting) =
      step(bot:, attack:, owner:, target:, at: 10_000 + period - 1)
    assert started(waiting) == []
    let #(_, next) = step(bot:, attack:, owner:, target:, at: 10_000 + period)
    assert started(next) == [#(900, 50)]
      as "from one cast's start to the next is the tooltip's time"
  })
}

pub fn a_bot_whose_target_is_gone_goes_back_to_its_owner_test() -> Nil {
  use <- owned_test.run(10_000)
  let attack = attack_of(artillery)
  let owner = here(20.0, 0.0)
  let bot = bot_step.new(place: here(0.0, 0.0))
  let #(bot, first) =
    step(bot:, attack:, owner:, target: Ok(foe(at: here(3.0, 0.0))), at: 0)
  assert started(first) == [#(900, 50)]
  assert runs(first) == [] as "it stands to fire, though its owner is far"
  let #(_, after) = step(bot:, attack:, owner:, target: Error(Nil), at: 500)
  assert struck(after) == [] as "a cast at a target that is gone does not go"
  assert list.contains(after, bot_step.Cancelled(900))
    as "the open cast is ended, else the client keeps it"
  let assert [path] = runs(after)
  assert creature_path.distance(from: creature_path.end(path), to: owner)
    <=. 2.51
}

pub fn an_attack_timer_of_a_bot_that_is_gone_does_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let summon =
    summon.Summon(
      key: summon.Key(cast_id: 1, effect_id: Spell4EffectsId(97_661), phase: 0),
      unit_id: 1_073_748_992,
      spell4_id: Spell4Id(artillery),
      spell4_base: Spell4BaseId(27_002),
      bot: summon.Bot(creature_id: Creature2Id(42_683), attack: None),
      limiter: None,
    )
  let out =
    summoned_unit.added(
      state: summoned_unit.new(),
      summon:,
      place: here(0.0, 0.0),
    )
  let assert Ok(running) =
    summoned_unit.timer_bot(state: out, timer: TimerId(50))
    as "the first bot's timer is 50"
  assert running.summon.key == summon.key
  let gone = summoned_unit.removed(state: out, key: summon.key)
  assert summoned_unit.timer_bot(state: gone, timer: TimerId(50)) == Error(Nil)
}

pub fn a_bruiserbot_follows_and_does_not_attack_yet_test() -> Nil {
  use <- owned_test.run(10_000)
  let attack = attack_of(bruiser)
  assert attack == None as "the Bruiserbot's blow is not built"
  let #(_, effects) =
    step(
      bot: bot_step.new(place: here(0.0, 0.0)),
      attack:,
      owner: here(10.0, 0.0),
      target: Ok(foe(at: here(1.0, 0.0))),
      at: 10_000,
    )
  assert started(effects) == []
  assert list.length(runs(effects)) == 1
}
