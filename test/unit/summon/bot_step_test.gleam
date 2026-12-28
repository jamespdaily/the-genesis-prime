//// One bot's step (genesis_prime/unit/summon/bot_step): where it goes and when it attacks.
//// Each attack is the plan of the client's summon row: the range and the cast time are the
//// attack spell's columns, the period is the one the summon's tooltip names (texts 390382
//// Artillerybot, 390229 Repairbot, 390920 Diminisherbot). The distances of the follow are
//// guesses after bezgelor.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/spell/spell_plan.{type BotAttack}
import genesis_prime/unit/summon/bot_step.{
  type Effect, type Target, Placed, Seen, Shielded, Struck, Swept, Target, Wait,
}
import gleam/float
import gleam/list
import gleam/option.{type Option, None, Some}
import support/pet_support
import tools/owned_test

const artillery = 42_814

const repair = 42_810

const bruiser = 42_894

const diminisher = 42_833

/// A creature picked for the bot, at this place.
fn foe(at place: Place) -> Target {
  sized_foe(at: place, hit_radius: 0.5)
}

fn step(
  bot bot: bot_step.Bot,
  attack attack: Option(BotAttack),
  owner owner: Place,
  target target: Option(Target),
  at now_ms: Int,
) -> #(bot_step.Bot, List(Effect)) {
  step_at(bot:, attack:, owner:, target:, speed: 8.0, at: now_ms)
}

/// `step` of a bot whose owner runs at `speed`.
fn step_at(
  bot bot: bot_step.Bot,
  attack attack: Option(BotAttack),
  owner owner: Place,
  target target: Option(Target),
  speed speed: Float,
  at now_ms: Int,
) -> #(bot_step.Bot, List(Effect)) {
  bot_step.step(
    bot:,
    attack:,
    seen: Seen(owner:, speed:, target:, spot: None, cast_id: 900, now_ms:),
  )
}

fn struck(effects: List(Effect)) -> List(#(Int, Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Struck(cast_id:, unit_id:, life:, ..) -> Ok(#(cast_id, unit_id, life))
      _ -> Error(Nil)
    }
  })
}

fn near(first: Float, second: Float) -> Bool {
  float.loosely_equals(first, second, tolerating: 0.01)
}

pub fn a_bot_runs_its_owners_trail_and_stops_short_test() -> Nil {
  use <- owned_test.run(5000)
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let #(bot, _) =
    step(
      bot:,
      attack: None,
      owner: pet_support.here(4.0, 0.0),
      target: None,
      at: 0,
    )
  let #(_, effects) =
    step(
      bot:,
      attack: None,
      owner: pet_support.here(4.0, 4.0),
      target: None,
      at: 100,
    )
  let assert [path] = pet_support.runs(effects) as "the owner is beyond 5 m"
  let end = creature_path.end(path)
  assert near(start_place.x(end), 4.0) && near(start_place.z(end), 1.5)
    as "it stops 2.5 m short of its owner"
  let taken_ms = creature_path.arrives_ms(path:, now_ms: 100) - 100
  assert taken_ms >= 686 && taken_ms <= 689
    as "5.5 m at 8 m/s: it runs the corner its owner turned, not the straight line"
}

pub fn a_bot_whose_owner_stays_near_sends_no_path_test() -> Nil {
  use <- owned_test.run(5000)
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let #(bot, first) =
    step(
      bot:,
      attack: None,
      owner: pet_support.here(4.9, 0.0),
      target: None,
      at: 0,
    )
  let #(_, second) =
    step(
      bot:,
      attack: None,
      owner: pet_support.here(0.0, 4.9),
      target: None,
      at: 500,
    )
  assert pet_support.runs(list.append(first, second)) == []
  let #(_, far) =
    step(
      bot:,
      attack: None,
      owner: pet_support.here(9.0, 0.0),
      target: None,
      at: 900,
    )
  assert list.length(pet_support.runs(far)) == 1 as "past 5 m it does run"
}

pub fn a_bot_too_far_behind_or_whose_owner_jumped_is_placed_beside_them_test() -> Nil {
  use <- owned_test.run(5000)
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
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
    step(
      bot:,
      attack: None,
      owner: pet_support.here(41.0, 0.0),
      target: None,
      at: 0,
    )
  beside(far, pet_support.here(41.0, 0.0))
  let #(_, jumped) = bot_step.beside(bot:, owner: pet_support.here(10.0, 0.0))
  beside(jumped, pet_support.here(10.0, 0.0))
}

pub fn a_bot_placed_beside_its_far_owner_is_stepped_again_at_once_test() -> Nil {
  use <- owned_test.run(5000)
  let owner = pet_support.here(41.0, 0.0)
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let #(bot, placed) = step(bot:, attack: None, owner:, target: None, at: 0)
  assert waits(placed) == [0]
  let #(_, again) = step(bot:, attack: None, owner:, target: None, at: 0)
  assert again == [] as "beside its owner, it is not woken again"
}

pub fn a_bot_out_of_range_closes_in_first_test() -> Nil {
  use <- owned_test.run(10_000)
  let at = pet_support.here(20.0, 0.0)
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let #(_, short) =
    step(
      bot:,
      attack: pet_support.attack_of(diminisher),
      owner: pet_support.here(1.0, 0.0),
      target: Some(foe(at:)),
      at: 10_000,
    )
  assert pet_support.started(short) == [] as "Spell4 34429 reaches 6 m"
  let assert [path] = pet_support.runs(short)
  assert creature_path.distance(from: creature_path.end(path), to: at) <=. 6.5
  let #(_, long) =
    step(
      bot:,
      attack: pet_support.attack_of(artillery),
      owner: pet_support.here(1.0, 0.0),
      target: Some(foe(at:)),
      at: 10_000,
    )
  assert pet_support.started(long) == [#(900, Some(50))]
    as "Spell4 34521 reaches 30 m and fires where it stands"
  assert pet_support.runs(long) == []
}

pub fn a_bot_attacks_at_the_period_its_tooltip_names_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([#(artillery, 2000), #(diminisher, 2000), #(repair, 3000)], fn(row) {
    let #(spell4_id, period) = row
    let attack = pet_support.attack_of(spell4_id)
    let owner = pet_support.here(1.0, 0.0)
    let target = Some(foe(at: pet_support.here(2.0, 0.0)))
    let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
    let #(bot, first) = step(bot:, attack:, owner:, target:, at: 10_000)
    assert pet_support.started(first) == [#(900, Some(50))]
    let #(bot, early) = step(bot:, attack:, owner:, target:, at: 10_499)
    assert struck(early) == []
    let #(bot, go) = step(bot:, attack:, owner:, target:, at: 10_500)
    assert struck(go) == [#(900, 50, 1)] as "the attack's cast time is 500 ms"
    let #(bot, waiting) =
      step(bot:, attack:, owner:, target:, at: 10_000 + period - 1)
    assert pet_support.started(waiting) == []
    let #(_, next) = step(bot:, attack:, owner:, target:, at: 10_000 + period)
    assert pet_support.started(next) == [#(900, Some(50))]
      as "from one cast's start to the next is the tooltip's time"
  })
}

pub fn a_bot_whose_target_is_gone_goes_back_to_its_owner_test() -> Nil {
  use <- owned_test.run(10_000)
  let attack = pet_support.attack_of(artillery)
  let owner = pet_support.here(20.0, 0.0)
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let #(bot, first) =
    step(
      bot:,
      attack:,
      owner:,
      target: Some(foe(at: pet_support.here(3.0, 0.0))),
      at: 0,
    )
  assert pet_support.started(first) == [#(900, Some(50))]
  assert pet_support.runs(first) == []
    as "it stands to fire, though its owner is far"
  let #(_, after) = step(bot:, attack:, owner:, target: None, at: 500)
  assert struck(after) == [] as "a cast at a target that is gone does not go"
  assert list.contains(after, bot_step.Ended(900))
    as "the open cast is ended, else the client keeps it"
  let assert [path] = pet_support.runs(after)
  assert creature_path.distance(from: creature_path.end(path), to: owner)
    <=. 2.51
}

pub fn a_bot_that_does_not_run_is_stopped_and_not_woken_test() -> Nil {
  use <- owned_test.run(10_000)
  let still = fn(bot, attack, owner, target, now_ms) {
    step_at(bot:, attack:, owner:, target:, speed: 0.0, at: now_ms).1
  }
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let #(running, _) =
    step(
      bot:,
      attack: None,
      owner: pet_support.here(10.0, 0.0),
      target: None,
      at: 0,
    )
  list.each(
    [
      #(
        "following",
        still(bot, None, pet_support.here(10.0, 0.0), None, 100),
        [],
      ),
      #(
        "closing in",
        still(
          bot,
          pet_support.attack_of(diminisher),
          pet_support.here(1.0, 0.0),
          Some(foe(at: pet_support.here(20.0, 0.0))),
          100,
        ),
        [],
      ),
      // Its viewers still run it along the path it was sent: 8 m/s for 500 ms.
      #(
        "running",
        still(running, None, pet_support.here(0.0, 20.0), None, 500),
        [
          Placed(pet_support.here(4.0, 0.0)),
        ],
      ),
    ],
    fn(row) {
      let #(name, effects, expected) = row
      assert effects == expected as name
    },
  )
}

pub fn a_bot_sent_at_a_target_of_no_size_attacks_when_it_arrives_test() -> Nil {
  use <- owned_test.run(10_000)
  let origin = pet_support.here(0.0, 0.0)
  let short =
    list.filter(
      [
        #(diminisher, pet_support.here(20.0, 0.0)),
        #(diminisher, pet_support.here(7.3, 4.1)),
        #(diminisher, pet_support.here(11.7, -3.9)),
        #(diminisher, pet_support.here(-9.2, 13.6)),
        #(diminisher, pet_support.here(3.3, 8.8)),
        #(diminisher, pet_support.here(-12.5, -17.25)),
        #(artillery, pet_support.here(40.0, 0.0)),
        #(artillery, pet_support.here(31.7, 12.9)),
        #(artillery, pet_support.here(-28.4, 33.3)),
        #(artillery, pet_support.here(17.1, -44.6)),
        #(artillery, pet_support.here(55.5, 5.5)),
        #(repair, pet_support.here(23.9, 36.2)),
      ],
      fn(row) {
        let #(spell4_id, at) = row
        let attack = pet_support.attack_of(spell4_id)
        let target =
          Some(Target(unit_id: 50, life: 1, place: at, hit_radius: 0.0))
        let #(bot, sent) =
          step(
            bot: bot_step.new(place: origin),
            attack:,
            owner: origin,
            target:,
            at: 10_000,
          )
        let assert [path] = pet_support.runs(sent)
          as "the target is out of range"
        let #(_, there) =
          step(
            bot:,
            attack:,
            owner: origin,
            target:,
            at: creature_path.arrives_ms(path:, now_ms: 10_000),
          )
        pet_support.started(there) == []
      },
    )
  assert short == [] as "each of these bots casts when it arrives"
}

/// A creature picked for the bot, at this place, of this hit radius.
fn sized_foe(at place: Place, hit_radius hit_radius: Float) -> Target {
  Target(unit_id: 50, life: 1, place:, hit_radius:)
}

/// Another creature picked for the bot.
fn another() -> Target {
  Target(
    unit_id: 51,
    life: 1,
    place: pet_support.here(2.0, 0.0),
    hit_radius: 0.5,
  )
}

fn pulses(effects: List(Effect)) -> List(#(Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Swept(cast_id:, phase:, ..) -> Ok(#(cast_id, phase))
      _ -> Error(Nil)
    }
  })
}

fn shields(effects: List(Effect)) -> Int {
  list.count(effects, fn(effect) {
    case effect {
      Shielded(..) -> True
      _ -> False
    }
  })
}

fn waits(effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Wait(after_ms:) -> Ok(after_ms)
      _ -> Error(Nil)
    }
  })
}

/// The step of a bot by its owner at 1 m, at the creature `target`, at `now_ms`.
fn at_target(
  bot bot: bot_step.Bot,
  attack attack: Option(BotAttack),
  target target: Option(Target),
  at now_ms: Int,
) -> #(bot_step.Bot, List(Effect)) {
  step(bot:, attack:, owner: pet_support.here(1.0, 0.0), target:, at: now_ms)
}

/// A bot of the summon spell `spell4_id` that stands by its owner and starts a cast at a foe
/// 2 m away at 10,000 ms.
fn casting_at_10_000(spell4_id: Int) -> #(bot_step.Bot, Option(BotAttack)) {
  let attack = pet_support.attack_of(spell4_id)
  let #(bot, effects) =
    at_target(
      bot: bot_step.new(place: pet_support.here(0.0, 0.0)),
      attack:,
      target: Some(foe(at: pet_support.here(2.0, 0.0))),
      at: 10_000,
    )
  assert list.length(pet_support.started(effects)) == 1
  #(bot, attack)
}

pub fn a_bruiserbot_closes_to_its_areas_radius_test() -> Nil {
  use <- owned_test.run(10_000)
  let attack = pet_support.attack_of(bruiser)
  // The area selects by the target's point, so neither hit radius widens the reach.
  list.each([#(0.5, 3.4), #(2.0, 4.0)], fn(row) {
    let #(hit_radius, x) = row
    let at = pet_support.here(x, 0.0)
    let target = Some(sized_foe(at:, hit_radius:))
    let #(bot, sent) =
      at_target(
        bot: bot_step.new(place: pet_support.here(0.0, 0.0)),
        attack:,
        target:,
        at: 10_000,
      )
    assert pet_support.started(sent) == [] as "further than the area's 3 m"
    let assert [path] = pet_support.runs(sent)
    assert creature_path.distance(from: creature_path.end(path), to: at) <=. 3.0
    let #(_, there) =
      at_target(
        bot:,
        attack:,
        target:,
        at: creature_path.arrives_ms(path:, now_ms: 10_000),
      )
    assert pet_support.started(there) == [#(900, None)]
      as "it casts once within 3 m, at itself (Spell4TargetMechanics 6)"
  })
}

pub fn a_target_gone_between_pulses_ends_the_channel_with_no_second_blow_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #("the target is gone", None),
      #("another creature is picked", Some(another())),
    ],
    fn(row) {
      let #(name, gone) = row
      let #(bot, attack) = casting_at_10_000(bruiser)
      let #(bot, first) =
        at_target(
          bot:,
          attack:,
          target: Some(foe(at: pet_support.here(2.0, 0.0))),
          at: 10_250,
        )
      assert pulses(first) == [#(900, 0)] as name
      let #(bot, after) = at_target(bot:, attack:, target: gone, at: 10_600)
      assert list.contains(after, bot_step.Ended(900)) as name
      let #(_, late) = at_target(bot:, attack:, target: gone, at: 11_100)
      assert pulses(list.append(after, late)) == [] as name
    },
  )
}

pub fn a_jump_between_the_two_pulses_finishes_the_cast_with_no_second_blow_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(bot, attack) = casting_at_10_000(bruiser)
  let target = Some(foe(at: pet_support.here(2.0, 0.0)))
  let #(bot, first) = at_target(bot:, attack:, target:, at: 10_250)
  assert pulses(first) == [#(900, 0)]
  let #(bot, jumped) = bot_step.beside(bot:, owner: pet_support.here(1.0, 0.0))
  assert list.first(jumped) == Ok(bot_step.Ended(900))
  let #(_, after) = at_target(bot:, attack:, target:, at: 11_100)
  assert pulses(after) == []
}

pub fn a_late_step_carries_out_every_blow_whose_time_has_passed_test() -> Nil {
  use <- owned_test.run(10_000)
  let target = Some(foe(at: pet_support.here(2.0, 0.0)))
  let #(bot, attack) = casting_at_10_000(bruiser)
  let #(_, both) = at_target(bot:, attack:, target:, at: 11_100)
  assert pulses(both) == [#(900, 0), #(900, 1)]
  assert !list.contains(both, bot_step.Ended(900)) as "it ends at 1,500 ms"
  let #(_, over) = at_target(bot:, attack:, target:, at: 11_600)
  assert pulses(over) == [#(900, 0), #(900, 1)]
  assert list.contains(over, bot_step.Ended(900))
  let #(bot, attack) = casting_at_10_000(repair)
  let #(_, shot) = at_target(bot:, attack:, target:, at: 10_800)
  assert struck(shot) == [#(900, 50, 1)]
  assert shields(shot) == 1 as "due 250 ms after the shot"
}

pub fn a_step_waits_for_the_earliest_thing_still_due_test() -> Nil {
  use <- owned_test.run(10_000)
  let target = Some(foe(at: pet_support.here(2.0, 0.0)))
  let #(bot, attack) = casting_at_10_000(bruiser)
  let #(bot, first) = at_target(bot:, attack:, target:, at: 10_250)
  assert waits(first) == [750] as "the next pulse"
  let #(bot, second) = at_target(bot:, attack:, target:, at: 11_000)
  assert waits(second) == [500] as "the channel's end"
  let #(_, over) = at_target(bot:, attack:, target:, at: 11_500)
  assert waits(over) == [500] as "the next cast, 2 s from the last one's start"
  // The shot is at 500 ms and the shield at 750 ms.
  list.each(
    [
      #("running after the shot", pet_support.here(30.0, 0.0), 1),
      #("standing by the owner after a kill", pet_support.here(1.0, 0.0), 0),
    ],
    fn(row) {
      let #(name, owner, sent) = row
      let #(bot, attack) = casting_at_10_000(repair)
      let #(bot, shot) = at_target(bot:, attack:, target:, at: 10_500)
      assert waits(shot) == [250] as name
      let #(bot, after) = step(bot:, attack:, owner:, target: None, at: 10_600)
      assert list.length(pet_support.runs(after)) == sent as name
      assert waits(after) == [150] as name
      // The shield is given: a bot still running waits for its arrival.
      let #(_, given) = step(bot:, attack:, owner:, target: None, at: 10_750)
      assert list.length(waits(given)) == sent as name
    },
  )
}

pub fn an_owed_shield_outlives_the_target_of_its_shot_test() -> Nil {
  use <- owned_test.run(10_000)
  let alive = Some(foe(at: pet_support.here(2.0, 0.0)))
  list.each(
    [
      #("the shot killed it", 10_500, None, 1),
      #("another creature is picked", 10_500, Some(another()), 1),
      #("the cast was dropped before its shot", 10_300, None, 0),
    ],
    fn(row) {
      let #(name, changed_ms, changed, given) = row
      let #(bot, attack) = casting_at_10_000(repair)
      let #(bot, before) =
        at_target(bot:, attack:, target: alive, at: changed_ms)
      let #(bot, lost) =
        at_target(bot:, attack:, target: changed, at: changed_ms + 100)
      let #(_, later) = at_target(bot:, attack:, target: changed, at: 10_750)
      assert shields(list.flatten([before, lost, later])) == given as name
    },
  )
}

/// The step of a bot that attacks nothing at this speed, its owner at `owner`.
fn walked(
  bot bot: bot_step.Bot,
  speed speed: Float,
  owner owner: Place,
  at now_ms: Int,
) -> #(bot_step.Bot, List(Effect)) {
  step_at(bot:, attack: None, owner:, target: None, speed:, at: now_ms)
}

/// The milliseconds the one path of the effects takes from `now_ms`.
fn taken_ms(effects: List(Effect), now_ms: Int) -> Int {
  let assert [path] = pet_support.runs(effects) as "the bot is sent on"
  creature_path.arrives_ms(path:, now_ms:) - now_ms
}

pub fn a_bot_that_cannot_run_keeps_its_owners_trail_test() -> Nil {
  use <- owned_test.run(10_000)
  // Held from the start while the owner turns a corner: 10 m, 10 m and 7.5 m at 8 m/s.
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let #(bot, _) =
    walked(bot:, speed: 0.0, owner: pet_support.here(10.0, 0.0), at: 0)
  let #(bot, _) =
    walked(bot:, speed: 0.0, owner: pet_support.here(10.0, 10.0), at: 100)
  let #(_, sent) =
    walked(bot:, speed: 8.0, owner: pet_support.here(10.0, 20.0), at: 200)
  let taken = taken_ms(sent, 200)
  assert taken >= 3436 && taken <= 3440
    as "it runs the corner, not the straight line's 2,519 ms"
  // Held while it runs: it keeps the way it had still to go.
  let #(bot, _) =
    walked(
      bot: bot_step.new(place: pet_support.here(0.0, 0.0)),
      speed: 8.0,
      owner: pet_support.here(10.0, 0.0),
      at: 0,
    )
  let #(bot, held) =
    walked(bot:, speed: 0.0, owner: pet_support.here(10.0, 10.0), at: 500)
  assert list.contains(held, Placed(pet_support.here(4.0, 0.0)))
  let #(_, on) =
    walked(bot:, speed: 8.0, owner: pet_support.here(10.0, 10.0), at: 1000)
  let taken = taken_ms(on, 1000)
  assert taken >= 1413 && taken <= 1416
    as "3.5 m to where it was sent, then 7.8 m, not the straight 1,145 ms"
  // Held after it arrived at 7.5 m: it runs 2.5 m, 10 m and 7.5 m round the corner.
  let #(bot, _) =
    walked(
      bot: bot_step.new(place: pet_support.here(0.0, 0.0)),
      speed: 8.0,
      owner: pet_support.here(10.0, 0.0),
      at: 0,
    )
  let #(bot, _) =
    walked(bot:, speed: 8.0, owner: pet_support.here(10.0, 0.0), at: 2000)
  let #(bot, _) =
    walked(bot:, speed: 0.0, owner: pet_support.here(10.0, 10.0), at: 2100)
  let #(_, on) =
    walked(bot:, speed: 8.0, owner: pet_support.here(10.0, 20.0), at: 2200)
  let taken = taken_ms(on, 2200)
  assert taken >= 2499 && taken <= 2502
    as "20 m by the corner its owner turned, not the straight 2,227 ms"
}

pub fn a_follow_run_that_ends_within_reach_stays_on_the_owners_trail_test() -> Nil {
  use <- owned_test.run(10_000)
  // The corner of `a_bot_that_cannot_run_keeps_its_owners_trail_test`, run from 200 ms.
  let attack = pet_support.attack_of(diminisher)
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let #(bot, _) =
    walked(bot:, speed: 0.0, owner: pet_support.here(10.0, 0.0), at: 0)
  let #(bot, _) =
    walked(bot:, speed: 0.0, owner: pet_support.here(10.0, 10.0), at: 100)
  let #(bot, _) =
    walked(bot:, speed: 8.0, owner: pet_support.here(10.0, 20.0), at: 200)
  // A creature its path ends within reach of, gone before the bot is near it.
  let #(bot, kept) =
    step(
      bot:,
      attack:,
      owner: pet_support.here(10.0, 20.0),
      target: Some(foe(at: pet_support.here(10.0, 17.0))),
      at: 500,
    )
  assert pet_support.runs(kept) == []
  let #(_, on) =
    walked(bot:, speed: 8.0, owner: pet_support.here(10.0, 30.0), at: 700)
  assert taken_ms(on, 700) >= 3900
    as "it still runs the corner, not straight at its owner"
}

pub fn a_pet_follows_and_never_attacks_test() -> Nil {
  use <- owned_test.run(5000)
  // The owner is 20 m off and a creature that fights it stands between them: the pet, which
  // has no attack, runs to 2.5 m short of its owner at the pace of its way, 17.5 m in
  // 1,250 ms (bezgelor).
  let bot = bot_step.new(place: pet_support.here(0.0, 0.0))
  let owner = pet_support.here(20.0, 0.0)
  let #(bot, effects) =
    step_at(
      bot:,
      attack: None,
      owner:,
      target: Some(foe(at: pet_support.here(10.0, 0.0))),
      speed: bot_step.pet_speed(bot:, owner:, now_ms: 0),
      at: 0,
    )
  let assert [bot_step.Ran(path:), Wait(after_ms:)] = effects
    as "a run and nothing else"
  assert near(start_place.x(creature_path.end(path)), 17.5)
  assert after_ms >= 1249 && after_ms <= 1251
  assert bot_step.casting_at(bot) == None
}
