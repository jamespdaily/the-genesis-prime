//// A boss's ground field (castMethod 3, ChanneledField) in his fight: Stormtalon's Lightning
//// Storm (Spell4 39826: castTime 1500, channelInitialDelay 1500, channelPulseTime 1000,
//// channelMaxTime 10000) and Ondu's Plague Splatter (43316: 1500, 500, 500, 10000). The go
//// counts are the client's, (max - delay + pulse) / pulse (`0x14053d1f0`); that the pulses
//// count from the cast's start, and every rule of what ends a field, are the server's choices.
////
//// The fight is driven by its rule alone (`support/boss_fight_support`): player 1 approaches
//// at 0 ms, 4 m ahead of the boss, and the first attack tick, at 1500 ms, casts the field. A
//// field stands where its target stood then: a circle of 3 m (TelegraphDamage 2301) for
//// Stormtalon. Its 0x7ff is cast on a unit at that spot (Creature2 37388 for Stormtalon,
//// `Spell4Base.creature2IdPositionalAoe`), which the viewers are told of before it.

import genesis_prime/data/message/spell_started.{type SpellStarted}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/shared/creature/boss_ability.{Row, Special}
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/field_unit.{FieldUnit}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/creature/creature_fight
import gleam/list
import support/boss_fight_support.{type Fight, Fight}
import support/fixture_tables
import support/route_walk_support
import tools/owned_test

const stormtalon = 17_163

const ondu = 28_721

const storm = 39_826

const splatter = 43_316

const forge_lava = 47_977

/// A charge of Stormtalon's kit with a cast bar.
const later_cast = 39_596

/// Stormtalon's auto-attack in his kit (migration 0128).
const stormtalon_auto = 39_579

/// The time of the first attack tick, which casts a field due as the fight starts.
const cast_at = 1500

/// The fight with a field of this boss due as it starts, at the time its 0x7ff goes out.
fn field_cast(creature_id creature_id: Int, spell4_id spell4_id: Int) -> Fight {
  boss_fight_support.fought(rows: [
    boss_fight_support.kit_special(creature_id, spell4_id, 0),
  ])
  |> boss_fight_support.run(cast_at)
}

/// The times of the 0x7f4s of the one cast of `spell4_id`, counted from its 0x7ff.
fn go_times(fight: Fight, spell4_id: Int) -> List(Int) {
  list.map(
    boss_fight_support.went(
      fight,
      boss_fight_support.one_cast(fight, spell4_id).cast_id,
    ),
    fn(go) { go.0 - cast_at },
  )
}

/// Stormtalon's nine pulse times, from the cast's start.
fn storm_times() -> List(Int) {
  [1500, 2500, 3500, 4500, 5500, 6500, 7500, 8500, 9500]
}

/// The times at which the attack ticks still to fire are due.
fn attack_ticks(fight: Fight) -> List(Int) {
  list.filter_map(fight.timers, fn(armed) {
    case armed.2 {
      creature_fight.AttackTick(..) -> Ok(armed.0)
      _ -> Error(Nil)
    }
  })
}

/// The delays of the attack ticks started at `at_ms`.
fn ticks_armed(fight: Fight, at_ms at_ms: Int) -> List(Int) {
  list.filter_map(fight.log, fn(logged) {
    case logged.1 {
      creature_fight.StartTimer(timer: creature_fight.AttackTick(..), after_ms:)
        if logged.0 == at_ms
      -> Ok(after_ms)
      _ -> Error(Nil)
    }
  })
}

/// Whether a go or finish timer is still to fire.
fn waits_on_a_go(fight: Fight) -> Bool {
  list.any(fight.timers, fn(armed) {
    case armed.2 {
      creature_fight.CastEnds(..) -> True
      _ -> False
    }
  })
}

/// The times after `ms` at which the boss was sent along a path.
fn paths_after(fight: Fight, ms: Int) -> List(Int) {
  list.filter_map(boss_fight_support.news(fight), fn(said) {
    case said.1 {
      unit_news.CreatureMoved(..) if said.0 > ms -> Ok(said.0)
      _ -> Error(Nil)
    }
  })
}

fn walking(fight: Fight) -> Fight {
  Fight(..fight, fighter: creature_fight.Fighter(..fight.fighter, still: False))
}

pub fn a_creatures_field_has_the_gos_the_client_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  // The Spell4, its go count, and its first and last pulse. 47518 holds castTime 200 and a
  // channel of 0, 250 and 20000.
  list.each(
    [
      #(storm, 9, 1500, 9500),
      #(splatter, 20, 500, 10_000),
      #(47_518, 81, 0, 20_000),
    ],
    fn(case_) {
      let #(spell4_id, count, first, last) = case_
      let assert Ok(spell) =
        creature_attack.creature_spell(tables:, sources:, spell4_id:)
        as "the field is planned for a creature"
      let times = spell_plan.go_times_ms(spell:)
      assert #(list.length(times), list.first(times), list.last(times))
        == #(count, Ok(first), Ok(last))
        as "a creature's field has the channel's gos"
    },
  )
}

pub fn a_field_ends_at_its_channels_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight = field_cast(stormtalon, storm) |> boss_fight_support.run(20_000)
  assert go_times(fight, storm) == storm_times()
  assert boss_fight_support.finished(
      fight,
      boss_fight_support.one_cast(fight, storm).cast_id,
    )
    == [cast_at + 10_000]
    as "Stormtalon's cast ends 500 ms after its last pulse"
  let fight = field_cast(ondu, splatter) |> boss_fight_support.run(20_000)
  assert go_times(fight, splatter)
    == [
      500, 1000, 1500, 2000, 2500, 3000, 3500, 4000, 4500, 5000, 5500, 6000,
      6500, 7000, 7500, 8000, 8500, 9000, 9500, 10_000,
    ]
  assert boss_fight_support.finished(
      fight,
      boss_fight_support.one_cast(fight, splatter).cast_id,
    )
    == [cast_at + 10_000]
    as "Ondu's ends with its last pulse"
}

pub fn a_field_waits_for_its_last_answer_before_its_finish_test() -> Nil {
  use <- owned_test.run(60_000)
  // No strike is answered, so each go is written at its deadline, 1000 ms after it. The last
  // pulse's deadline, at 10500, falls after the finish at 10000.
  let fight =
    Fight(..field_cast(stormtalon, storm), silent: [#(10, storm)])
    |> boss_fight_support.run(20_000)
  assert go_times(fight, storm) == list.map(storm_times(), fn(ms) { ms + 1000 })
  assert boss_fight_support.finished(
      fight,
      boss_fight_support.one_cast(fight, storm).cast_id,
    )
    == [cast_at + 10_500]
}

pub fn a_boss_fights_on_after_a_fields_cast_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_auto(stormtalon, stormtalon_auto, 0),
      boss_fight_support.kit_special(stormtalon, storm, 1),
    ])
    |> walking
    |> boss_fight_support.run(cast_at)
  assert attack_ticks(fight) == [cast_at + 1500]
    as "one attack tick, at the end of the cast time"
  let fight =
    fight
    |> boss_fight_support.run(cast_at + 500)
    |> boss_fight_support.moved(
      player: 1,
      place: boss_fight_support.at(0.0, -20.0),
    )
    |> boss_fight_support.run(cast_at + 1499)
  assert paths_after(fight, cast_at) == []
    && boss_fight_support.struck(fight, stormtalon_auto) == []
    as "he stands still and strikes nothing for the cast time"
  let fight = boss_fight_support.run(fight, cast_at + 1500)
  assert list.contains(paths_after(fight, cast_at), cast_at + 1500)
    as "then he steps after his target"
  let fight =
    fight
    |> boss_fight_support.moved(
      player: 1,
      place: boss_fight_support.at(0.0, -4.0),
    )
    |> boss_fight_support.run(cast_at + 9000)
  let assert [#(auto_at, _), ..] =
    boss_fight_support.struck(fight, stormtalon_auto)
    as "and strikes with his auto-attack"
  assert list.any(go_times(fight, storm), fn(ms) { cast_at + ms > auto_at })
    as "while the field still pulses"
}

pub fn each_pulse_strikes_who_stands_inside_then_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight =
    field_cast(stormtalon, storm)
    |> boss_fight_support.joined(
      player: 2,
      place: boss_fight_support.at(0.0, -20.0),
    )
    |> boss_fight_support.run(cast_at + 1500)
  assert boss_fight_support.struck(fight, storm) == [#(cast_at + 1500, 10)]
  let fight =
    fight
    |> boss_fight_support.moved(
      player: 1,
      place: boss_fight_support.at(0.0, -20.0),
    )
    |> boss_fight_support.moved(
      player: 2,
      place: boss_fight_support.at(0.0, -4.0),
    )
    |> boss_fight_support.run(cast_at + 2500)
  assert boss_fight_support.struck(fight, storm)
    == [#(cast_at + 1500, 10), #(cast_at + 2500, 20)]
    as "one stepped out and one stepped in"
}

pub fn a_field_stays_where_it_was_placed_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight =
    field_cast(stormtalon, storm)
    |> walking
    |> boss_fight_support.run(cast_at + 1500)
    |> boss_fight_support.moved(
      player: 1,
      place: boss_fight_support.at(0.0, -20.0),
    )
    |> boss_fight_support.joined(
      player: 2,
      place: boss_fight_support.at(0.0, -4.0),
    )
    |> boss_fight_support.run(20_000)
  assert paths_after(fight, cast_at) != [] as "the boss walked after his target"
  let assert [#(_, first), ..later] = boss_fight_support.struck(fight, storm)
    as "it pulsed"
  assert first == 10
  assert list.length(later) == 8
    && list.all(later, fn(strike) { strike.1 == 20 })
    as "every later pulse strikes who stands at the spot, and not the target"
}

/// What takes hold of the boss in a row of the table below.
type Hit {
  Stun
  Throw
}

fn hit(fight: Fight, with: Hit) -> Fight {
  case with {
    Stun -> boss_fight_support.controlled(fight)
    Throw ->
      boss_fight_support.told(
        fight:,
        input: creature_fight.Thrown(
          throw: route_walk_support.knockback_throw(
            unit_at: boss_fight_support.at(0.0, -5.0),
          ),
        ),
      )
  }
}

/// How many times the guard was told of a broken cast.
fn breaks(fight: Fight) -> Int {
  list.count(fight.log, fn(logged) {
    case logged.1 {
      creature_fight.ChargeInterrupted(..) -> True
      _ -> False
    }
  })
}

pub fn a_stun_breaks_a_field_only_before_its_first_go_test() -> Nil {
  use <- owned_test.run(60_000)
  // The boss, the field, its go count, what takes hold, how long after the cast's start, and
  // whether that is before the first go (1500 ms for Stormtalon, 500 ms for Ondu).
  list.each(
    [
      #(stormtalon, storm, 9, Stun, 500, True),
      #(stormtalon, storm, 9, Throw, 500, True),
      #(ondu, splatter, 20, Stun, 200, True),
      #(ondu, splatter, 20, Throw, 200, True),
      // In the hold after the first go.
      #(ondu, splatter, 20, Stun, 700, False),
      #(ondu, splatter, 20, Throw, 700, False),
      #(stormtalon, storm, 9, Stun, 2000, False),
      #(stormtalon, storm, 9, Throw, 2000, False),
    ],
    fn(case_) {
      let #(creature_id, spell4_id, count, with, after, breaks_it) = case_
      let taken =
        field_cast(creature_id, spell4_id)
        |> boss_fight_support.run(cast_at + after)
        |> hit(with)
      let cast_id = boss_fight_support.one_cast(taken, spell4_id).cast_id
      case breaks_it {
        True -> {
          assert ticks_armed(taken, at_ms: cast_at + after) == [1500]
            && !waits_on_a_go(taken)
            as "one tick after the interval, and no go to come"
          // The hold is gone: freed, he steps after a target that has walked off.
          let freed = boss_fight_support.run(taken, cast_at + after + 400)
          let freed =
            Fight(
              ..freed,
              fighter: creature_fight.Fighter(
                ..freed.fighter,
                holds_a_state: False,
                attack_refused: False,
                turn_held: False,
                still: False,
              ),
            )
            |> boss_fight_support.moved(
              player: 1,
              place: boss_fight_support.at(0.0, -30.0),
            )
          assert paths_after(freed, cast_at + after + 399) != []
            as "the hold is dropped"
          let ran = taken |> hit(Stun) |> boss_fight_support.run(20_000)
          assert boss_fight_support.interrupted(ran, cast_id)
            == [cast_at + after]
            && boss_fight_support.finished(ran, cast_id) == []
            && boss_fight_support.went(ran, cast_id) == []
            && breaks(ran) == 1
            as "the cast is broken once, before any go"
        }
        False -> {
          let ran = boss_fight_support.run(taken, 20_000)
          assert list.length(boss_fight_support.went(ran, cast_id)) == count
            && list.length(boss_fight_support.finished(ran, cast_id)) == 1
            && boss_fight_support.interrupted(ran, cast_id) == []
            && breaks(ran) == 0
            as "from the first go on the field goes on to its end"
          assert after >= 1500 || attack_ticks(taken) == [cast_at + 1500]
            as "the tick the hold names ends it"
        }
      }
    },
  )
}

pub fn a_stun_drops_only_the_hold_of_the_field_it_breaks_test() -> Nil {
  use <- owned_test.run(60_000)
  // Forge Lava (Spell4 47977: castTime 0, first pulse at 1000) and Plague Splatter (castTime
  // 1500, first pulse at 500), cast in one moment: at 700 the first is broken, and the second,
  // past its first go, goes on in its hold.
  let taken =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(ondu, forge_lava, 0),
      boss_fight_support.kit_special(ondu, splatter, 1),
    ])
    |> boss_fight_support.run(cast_at + 700)
    |> hit(Stun)
  let cast_id = fn(spell4_id) {
    boss_fight_support.one_cast(taken, spell4_id).cast_id
  }
  assert boss_fight_support.interrupted(taken, cast_id(forge_lava))
    == [cast_at + 700]
    && boss_fight_support.interrupted(taken, cast_id(splatter)) == []
  assert ticks_armed(taken, at_ms: cast_at + 700) == []
    && attack_ticks(taken) == [cast_at + 1500]
    as "the second field's cast time still ends at its own time"
}

pub fn a_stun_breaks_a_later_cast_and_not_the_field_that_pulses_test() -> Nil {
  use <- owned_test.run(60_000)
  // Lightning Strikes (Spell4 39596) is cast at the tick that ends the field's cast time.
  let charge =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(stormtalon, storm, 0),
      boss_fight_support.kit_special(stormtalon, later_cast, 1),
    ])
    |> boss_fight_support.run(cast_at + 1600)
  let later = boss_fight_support.one_cast(charge, later_cast).cast_id
  let field = boss_fight_support.one_cast(charge, storm).cast_id
  let ran = charge |> hit(Stun) |> boss_fight_support.run(20_000)
  assert boss_fight_support.interrupted(ran, later) == [cast_at + 1600]
  assert boss_fight_support.interrupted(ran, field) == []
    && list.length(boss_fight_support.went(ran, field)) == 9
    && list.length(boss_fight_support.finished(ran, field)) == 1
    as "the field goes on to its end"
}

pub fn a_field_ends_once_with_its_boss_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = fn() { field_cast(stormtalon, storm) }
  let killed = fn(after) {
    boss_fight_support.told(
      fight: boss_fight_support.run(cast(), cast_at + after),
      input: creature_fight.Killed,
    )
  }
  // What ends the fight, and when the field ends with it.
  list.each(
    [
      #("death", killed(2000), cast_at + 2000),
      // A creature that cannot move leashes at the first tick that finds its target beyond the
      // leash range of 55 m.
      #(
        "leash",
        {
          let fight = cast()
          Fight(
            ..fight,
            fighter: creature_fight.Fighter(
              ..fight.fighter,
              can_move: False,
              still: False,
            ),
          )
          |> boss_fight_support.run(cast_at + 2000)
          |> boss_fight_support.moved(
            player: 1,
            place: boss_fight_support.at(0.0, -70.0),
          )
          |> boss_fight_support.run(cast_at + 3000)
        },
        cast_at + 3000,
      ),
      #(
        "the last target dead",
        Fight(..cast(), dead: [#(10, storm)])
          |> boss_fight_support.run(cast_at + 1500),
        cast_at + 1500,
      ),
      #("death between the last go and the finish", killed(9700), 11_200),
    ],
    fn(case_) {
      let #(_name, fight, end) = case_
      let cast_id = boss_fight_support.one_cast(fight, storm).cast_id
      let fight = boss_fight_support.run(fight, 30_000)
      assert boss_fight_support.finished(fight, cast_id) == [end]
        as "one 0x7fe, at the end"
      assert !waits_on_a_go(fight)
        && list.any(fight.log, fn(logged) {
          case logged.1 {
            creature_fight.CancelTimer(timer: creature_fight.CastEnds(..)) ->
              True
            _ -> False
          }
        })
        as "its timer is cancelled"
      assert list.all(boss_fight_support.struck(fight, storm), fn(strike) {
        strike.0 <= end
      })
        as "it strikes no more"
    },
  )
}

pub fn two_fields_of_one_spell_pulse_side_by_side_test() -> Nil {
  use <- owned_test.run(60_000)
  // A cooldown of 3000 ms, so the field is cast again at 4500 while the first still lies.
  let fight =
    boss_fight_support.fought(rows: [
      Row(stormtalon, storm, Special(0, 3000, 0, 100), 0),
    ])
    |> boss_fight_support.run(15_000)
  let assert [#(1500, first), #(4500, second), ..] =
    boss_fight_support.casts(fight, storm)
    as "two casts of the field, 3000 ms apart"
  assert first.cast_id != second.cast_id
  list.each([#(first, 1500), #(second, 4500)], fn(case_) {
    let #(start, from) = case_
    assert list.map(boss_fight_support.went(fight, start.cast_id), fn(go) {
        go.0 - from
      })
      == storm_times()
    assert boss_fight_support.finished(fight, start.cast_id) == [from + 10_000]
  })
  assert list.count(boss_fight_support.strikes(fight, storm), fn(strike) {
      strike.0 == 6000
    })
    == 2
    as "both pulse at once"
}

pub fn a_viewer_who_arrives_before_the_finish_sees_the_field_test() -> Nil {
  use <- owned_test.run(60_000)
  // 9700 ms after the start: every go is reached and the finish is still to come.
  let fight =
    field_cast(stormtalon, storm) |> boss_fight_support.run(cast_at + 9700)
  let start = boss_fight_support.one_cast(fight, storm)
  assert boss_fight_support.finished(fight, start.cast_id) == []
  let sent =
    creature_fight.arrival_news(
      state: fight.state,
      fighter: fight.fighter,
      now_ms: fight.now_ms,
    )
  assert list.any(sent, fn(news) {
    case news {
      unit_news.CastStarted(start: again) -> again.cast_id == start.cast_id
      _ -> False
    }
  })
    as "its 0x7ff again"
  assert list.count(sent, fn(news) {
      case news {
        unit_news.CastWent(go:) -> go.cast_id == start.cast_id
        _ -> False
      }
    })
    == 9
    as "and each of its gos"
}

/// The id of the unit of the field whose 0x7ff is `start`.
fn spot_unit(start: SpellStarted) -> Int {
  unit_id_range.field_unit_id(
    creature: boss_fight_support.boss_unit,
    cast_number: cast_state.number_of(cast_id: start.cast_id),
  )
}

pub fn a_field_is_cast_at_its_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight = field_cast(stormtalon, storm)
  let start = boss_fight_support.one_cast(fight, storm)
  let unit_id = spot_unit(start)
  let #(before, _) =
    list.split_while(boss_fight_support.news(fight), fn(said) {
      case said.1 {
        unit_news.CastStarted(..) -> False
        _ -> True
      }
    })
  let assert Ok(#(at_ms, unit_news.FieldStood(unit:, unit_id: stood, place:))) =
    list.last(before)
    as "the unit's 0x262 comes right before the 0x7ff"
  assert at_ms == cast_at && stood == unit_id
  assert unit
    == FieldUnit(
      creature_id: Creature2Id(37_388),
      display_info_id: 23_539,
      faction_id: 682,
    )
  assert place == boss_fight_support.at(0.0, -4.0) as "where its target stood"
  assert start.primary_target_unit_id == unit_id
  assert start.initial_positions != []
    && list.all(start.initial_positions, fn(position) {
      position.unit_id == unit_id
    })
    as "the circles are drawn at the unit"
}

pub fn a_field_strikes_after_its_first_target_has_left_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight =
    field_cast(stormtalon, storm)
    |> boss_fight_support.joined(
      player: 2,
      place: boss_fight_support.at(0.0, -4.0),
    )
    |> boss_fight_support.run(cast_at + 1500)
    |> boss_fight_support.left(player: 1)
    |> boss_fight_support.run(20_000)
  let after =
    list.filter(boss_fight_support.struck(fight, storm), fn(strike) {
      strike.0 > cast_at + 1500
    })
  assert list.map(after, fn(strike) { strike.1 })
    == [20, 20, 20, 20, 20, 20, 20, 20]
    as "each later pulse strikes who stands at the spot"
}

/// The news from the end of the cast `cast_id` on, the end's own first.
fn from_end(fight: Fight, cast_id: Int) -> List(#(Int, unit_news.News)) {
  list.drop_while(boss_fight_support.news(fight), fn(said) {
    case said.1 {
      unit_news.CastFinished(cast_id: ended)
      | unit_news.CastInterrupted(cast_id: ended) -> ended != cast_id
      _ -> True
    }
  })
}

pub fn a_field_unit_goes_after_its_finish_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = fn() { field_cast(stormtalon, storm) }
  // What ends the field, and when.
  list.each(
    [
      #("its time", boss_fight_support.run(cast(), 20_000), cast_at + 10_000),
      #(
        "death",
        boss_fight_support.told(
          fight: boss_fight_support.run(cast(), cast_at + 2000),
          input: creature_fight.Killed,
        ),
        cast_at + 2000,
      ),
      #(
        "leash",
        {
          let fight = cast()
          Fight(
            ..fight,
            fighter: creature_fight.Fighter(
              ..fight.fighter,
              can_move: False,
              still: False,
            ),
          )
          |> boss_fight_support.run(cast_at + 2000)
          |> boss_fight_support.moved(
            player: 1,
            place: boss_fight_support.at(0.0, -70.0),
          )
          |> boss_fight_support.run(cast_at + 3000)
        },
        cast_at + 3000,
      ),
      #(
        "a stun before the first go",
        boss_fight_support.run(cast(), cast_at + 500) |> hit(Stun),
        cast_at + 500,
      ),
    ],
    fn(case_) {
      let #(_name, fight, end) = case_
      let start = boss_fight_support.one_cast(fight, storm)
      let fight = boss_fight_support.run(fight, 30_000)
      let assert [#(ended_at, _), #(gone_at, unit_news.FieldGone(unit_id:)), ..] =
        from_end(fight, start.cast_id)
        as "the unit's 0x355 follows the cast's end"
      assert ended_at == end && gone_at == end && unit_id == spot_unit(start)
      assert list.count(boss_fight_support.news(fight), fn(said) {
          case said.1 {
            unit_news.FieldGone(..) -> True
            _ -> False
          }
        })
        == 1
        as "once"
    },
  )
}

pub fn a_viewer_who_arrives_gets_the_unit_before_the_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  // While it pulses, and after its last go with the finish still to come.
  list.each([cast_at + 3000, cast_at + 9700], fn(arrives_ms) {
    let fight =
      field_cast(stormtalon, storm) |> boss_fight_support.run(arrives_ms)
    let start = boss_fight_support.one_cast(fight, storm)
    let sent =
      creature_fight.arrival_news(
        state: fight.state,
        fighter: fight.fighter,
        now_ms: fight.now_ms,
      )
    let assert [
      unit_news.FieldStood(unit_id:, place:, ..),
      unit_news.CastStarted(start: again),
      ..
    ] =
      list.drop_while(sent, fn(news) {
        case news {
          unit_news.FieldStood(..) -> False
          _ -> True
        }
      })
      as "the unit, then the 0x7ff"
    assert unit_id == spot_unit(start)
      && again.cast_id == start.cast_id
      && again.primary_target_unit_id == unit_id
      && place == boss_fight_support.at(0.0, -4.0)
  })
}
