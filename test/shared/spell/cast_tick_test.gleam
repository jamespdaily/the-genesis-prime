//// Damage and heals over time in the cast rule: a go arms the ticks of each periodic row
//// on each unit it reached, a damage tick asks its unit for a strike round of its own and
//// writes its 0x7f8 when the round closes, a heal tick heals the caster, and the cast's
//// 0x7fe waits for its last tick (`opcode.0x7f8`, `cast.miss_after_finish`).
////
//// The spell is a planted child of base 3 with no rows of its own: a damage row reaches
//// the go through the round's `ticking` (genesis_prime/unit/spell/strike), so the go strikes
//// with the rows the test gives it. The schedules are planted for the test; how a row's
//// times give its schedule is genesis_prime/shared/spell/ticking's.

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/combat_log
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription, SpellDamageDescription,
}
import genesis_prime/data/message/spell_effect_bit.{SpellEffectBit}
import genesis_prime/data/message/spell_effect_info.{SpellEffectInfo}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_effect_tick.{
  type SpellEffectTick, SpellEffectTick,
}
import genesis_prime/data/message/spell_failed
import genesis_prime/data/message/spell_finished
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_started
import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId}
import genesis_prime/data/table/spell4_effects
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/combat/damage.{Formula, Parameter}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/combat/rating
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/spell_area.{DamageEffect, TickingDamage}
import genesis_prime/shared/spell/spell_plan.{
  type Spell, AimsAtArea, AimsAtCaster,
}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/ticking.{Schedule, Ticks}
import genesis_prime/shared/unit/unit_news.{type News, CastTicked}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/set
import gleam/string
import shared/quest/prerequisite_support as prerequisites
import support/fixture_tables
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support

/// The planted base 3 is bag index 11 (`cast_support.abilities`).
const bag_of_base_3 = 11

const press_ms = 1000

/// Paralytic Surge's damage row (Spell4Effects 96125), its own formula and type.
fn surge_blow() -> spell_area.DamageEffect {
  DamageEffect(
    effect_id: Spell4EffectsId(96_125),
    damage_type: 2,
    delay_ms: 0,
    phase_flags: -1,
    aim: AimsAtArea,
    formula: damage.Formula(multiplier: 1.0, base: 0.0, parameters: [
      Parameter(kind: 12, value: 0.0935),
      Parameter(kind: 13, value: 0.0935),
      Parameter(kind: 10, value: 8.14),
    ]),
    threat_multiplier: 1.0,
    condition: spell_plan.Always,
    tag: spend.always,
  )
}

/// The row ticking with no delay, every 2000 ms for 6000 ms: three ticks, at 2000, 4000
/// and 6000 after the go.
fn every_two_seconds() -> ticking.Schedule {
  Schedule(delay_ms: 0, tick_ms: 2000, duration_ms: 6000, count: Ticks(3))
}

fn surge_ticking() -> List(spell_area.TickingDamage) {
  [TickingDamage(damage: surge_blow(), schedule: every_two_seconds())]
}

fn surge() -> Spell {
  support.child(spell4_id: 58_591, base: 3)
}

/// A hit on the creature `unit_id` in its third life, with no description of its own
/// and these periodic rows.
fn hit_ticking(
  unit_id unit_id: Int,
  ticking ticking: List(spell_area.TickingDamage),
) -> cast_state.Struck {
  support.hit_with(
    unit_id:,
    unit: cast_state.HitCreature(life: 3),
    descriptions: [],
    controls: [],
    ticking:,
  )
}

// ---- the driver: the clock, the timers and the tick rounds are the test's ----

/// What the creature answers a tick's strike: its round closes at once with this, or
/// stays open.
type Answer {
  Answered(struck: Option(cast_state.Struck))
  Held
}

/// The rule's state after a run, each step's time and effects, the timers left
/// pending with their due times, and the tick strikes left open.
type Run {
  Run(
    state: State,
    steps: List(#(Int, List(Effect))),
    pending: List(#(Int, TimerId)),
    held: List(cast_state.TickAsked),
  )
}

/// A press of base 3 at `press_ms` whose go strikes `struck`, with its tick strikes
/// answered by `answer`.
fn pressed(
  plans plans: spell_plan.Plans,
  caster caster: Caster,
  struck struck: List(cast_state.Struck),
  answer answer: fn(Int, cast_state.TickAsked) -> Answer,
) -> Run {
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state: cast_state.new(),
      caster:,
      bag_index: bag_of_base_3,
      target: 0,
      at: press_ms,
    )
  let #(state, effects, held) =
    settled(caster:, state:, effects: raw, at: press_ms, struck:, answer:)
  Run(
    state:,
    steps: [#(press_ms, effects)],
    pending: support.due_of(effects:, now_ms: press_ms),
    held:,
  )
}

/// Every pending timer due at `until_ms` or before fires, earliest first and, at one
/// time, in the order it was started; each go strikes `struck` and each tick strike is
/// answered by `answer`.
fn ran(
  caster caster: Caster,
  run run: Run,
  until_ms until_ms: Int,
  struck struck: List(cast_state.Struck),
  answer answer: fn(Int, cast_state.TickAsked) -> Answer,
) -> Run {
  case list.sort(run.pending, by_due) {
    [#(due, timer), ..rest] if due <= until_ms -> {
      let #(state, raw) =
        support.fired_raw_as(caster:, state: run.state, timer:, at: due)
      let #(state, effects, held) =
        settled(caster:, state:, effects: raw, at: due, struck:, answer:)
      ran(
        caster:,
        run: Run(
          state:,
          steps: list.append(run.steps, [#(due, effects)]),
          pending: pending_after(pending: rest, effects:, at: due),
          held: list.append(run.held, held),
        ),
        until_ms:,
        struck:,
        answer:,
      )
    }
    sorted -> Run(..run, pending: sorted)
  }
}

/// The run after a step the test takes itself at `at`: its effects recorded and its
/// timers taken in.
fn stepped(
  run run: Run,
  at at: Int,
  taken taken: #(State, List(Effect)),
) -> Run {
  let #(state, effects) = taken
  Run(
    ..run,
    state:,
    steps: list.append(run.steps, [#(at, effects)]),
    pending: pending_after(pending: run.pending, effects:, at:),
  )
}

fn pending_after(
  pending pending: List(#(Int, TimerId)),
  effects effects: List(Effect),
  at at: Int,
) -> List(#(Int, TimerId)) {
  let cancelled = support.cancelled_timers(effects:)
  list.append(
    list.filter(pending, fn(other) { !list.contains(cancelled, other.1) }),
    support.due_of(effects:, now_ms: at),
  )
}

fn by_due(first: #(Int, TimerId), second: #(Int, TimerId)) -> order.Order {
  let TimerId(first_id) = first.1
  let TimerId(second_id) = second.1
  int.compare(first.0, second.0)
  |> order.break_tie(int.compare(first_id, second_id))
}

/// The strikes of the effects answered as gos that struck `struck`, and each tick
/// strike answered by `answer`, an answered one closing its round at the same time.
fn settled(
  caster caster: Caster,
  state state: State,
  effects effects: List(Effect),
  at at: Int,
  struck struck: List(cast_state.Struck),
  answer answer: fn(Int, cast_state.TickAsked) -> Answer,
) -> #(State, List(Effect), List(cast_state.TickAsked)) {
  let #(state, effects) =
    support.answered_as(caster:, state:, effects:, at:, struck:, rolls: [])
  list.fold(
    support.tick_strikes(effects:),
    #(state, effects, []),
    fn(so_far, asked) {
      let #(state, effects, held) = so_far
      case answer(at, asked) {
        Held -> #(state, effects, list.append(held, [asked]))
        Answered(struck:) -> {
          let #(state, more) =
            cast.ticked(
              cast: state,
              caster:,
              now: support.at(ms: at),
              asked:,
              struck:,
            )
          #(state, list.append(effects, more), held)
        }
      }
    },
  )
}

/// Every tick lands on its unit for 8 health, killing it when `killed` is 1.
fn landed(killed killed: Int) -> fn(Int, cast_state.TickAsked) -> Answer {
  fn(_, asked: cast_state.TickAsked) {
    Answered(struck: Some(tick_hit(asked:, killed:)))
  }
}

fn tick_hit(
  asked asked: cast_state.TickAsked,
  killed killed: Int,
) -> cast_state.Struck {
  support.hit_with(
    unit_id: asked.unit_id,
    unit: cast_state.HitCreature(life: asked.life),
    descriptions: [
      hit.Description(
        spell4_effects_id: asked.effect_id.value,
        delay_ms: 0,
        damage: tick_damage(killed:),
      ),
    ],
    controls: [],
    ticking: [],
  )
}

fn tick_damage(killed killed: Int) -> SpellDamageDescription {
  support.landed_damage(
    amount: 8,
    killed:,
    combat_result: combat_result.Hit,
    damage_type: damage_type.Tech,
  )
}

fn held(_: Int, _: cast_state.TickAsked) -> Answer {
  Held
}

// ---- what the steps hold ----

/// Each tick strike of the run as its time, the go of its schedule and its tick.
fn strikes_of(run run: Run) -> List(#(Int, Int, Int)) {
  list.flat_map(run.steps, fn(step) {
    list.map(support.tick_strikes(effects: step.1), fn(asked) {
      #(step.0, asked.go, asked.tick)
    })
  })
}

fn ids(effects effects: List(Effect)) -> List(Int) {
  list.map(support.writes(effects:), fn(frame) { frame.message_id })
}

/// The 0x7f8 the effects write, decoded.
fn ticks_of(effects effects: List(Effect)) -> List(SpellEffectTick) {
  support.frames_of(message_id: spell_effect_tick.message_id, effects:)
  |> list.map(fn(frame) {
    let assert Ok(tick) = spell_effect_tick.decode(frame.body)
    tick
  })
}

fn all_ticks(run run: Run) -> List(#(Int, SpellEffectTick)) {
  list.flat_map(run.steps, fn(step) {
    list.map(ticks_of(effects: step.1), fn(tick) { #(step.0, tick) })
  })
}

/// The 0x7f8 the map is told.
fn ticks_told(effects effects: List(Effect)) -> List(News) {
  list.filter(support.tells(effects:), fn(tell) {
    case tell {
      CastTicked(..) -> True
      _ -> False
    }
  })
}

/// No 0x7f8 of a cast follows its 0x7fe (`opcode.0x7fe`: the cast is gone from the
/// client then, and a later 0x7f8 for it is dropped, `0x140561c30`).
fn no_tick_after_finish(run run: Run) -> Nil {
  let frames: List(Frame) =
    list.flat_map(run.steps, fn(step) { support.writes(effects: step.1) })
  let _finished =
    list.fold(frames, set.new(), fn(finished, frame) {
      case frame.message_id {
        id if id == spell_finished.message_id ->
          set.insert(finished, support.finished_cast_id(frame))
        id if id == spell_effect_tick.message_id -> {
          let assert Ok(tick) = spell_effect_tick.decode(frame.body)
          assert !set.contains(finished, tick.cast_id)
            as "no 0x7f8 of a cast follows its 0x7fe"
          finished
        }
        _ -> finished
      }
    })
  Nil
}

/// A run of the surge on creature 10 to its end, every tick landing.
fn surge_run(answer answer: fn(Int, cast_state.TickAsked) -> Answer) -> Run {
  surge_ran(spell: surge(), ticking: surge_ticking(), answer:, until_ms: 20_000)
}

/// The press of the spell, whose go strikes unit 10 with this ticking damage, and the run of
/// its timers up to `until_ms`, each tick answered by `answer`.
fn surge_ran(
  spell spell: Spell,
  ticking ticking: List(spell_area.TickingDamage),
  answer answer: fn(Int, cast_state.TickAsked) -> Answer,
  until_ms until_ms: Int,
) -> Run {
  let struck = [hit_ticking(unit_id: 10, ticking:)]
  pressed(
    plans: support.plans_of([spell]),
    caster: support.caster(),
    struck:,
    answer:,
  )
  |> fn(run) {
    ran(caster: support.caster(), run:, until_ms:, struck:, answer:)
  }
}

// ---- the tests ----

pub fn the_go_arms_its_ticks_in_its_own_step_test() -> Nil {
  use <- owned_test.run(5000)
  let run =
    pressed(
      plans: support.plans_of([surge()]),
      caster: support.caster(),
      struck: [hit_ticking(unit_id: 10, ticking: surge_ticking())],
      answer: held,
    )
  let assert [#(_, effects)] = run.steps
  assert ids(effects:)
    |> list.filter(fn(id) {
      id == spell_go.message_id || id == spell_finished.message_id
    })
    == [spell_go.message_id]
    as "the go writes its 0x7f4 and the cast lingers on its node: no 0x7fe yet"
  assert list.map(support.started_timers(effects:), fn(started) { started.1 })
    == [2000, 6000]
    as "the step that writes the 0x7f4 starts the first tick's timer, 2000 ms on (delay 0 plus one tick), and the node's end at its durationTime, 6000 ms on, so no state holds the go without its ticks"
  let longer =
    pressed(
      plans: support.plans_of([surge()]),
      caster: support.caster(),
      struck: [
        hit_ticking(unit_id: 10, ticking: [
          TickingDamage(
            damage: surge_blow(),
            schedule: Schedule(
              delay_ms: 0,
              tick_ms: 2000,
              duration_ms: 7000,
              count: Ticks(3),
            ),
          ),
        ]),
      ],
      answer: held,
    )
  let assert [#(_, effects)] = longer.steps
  assert list.map(support.started_timers(effects:), fn(started) { started.1 })
    == [2000, 7000]
    as "a durationTime of 7000 with a tickTime of 2000 gives three ticks, and the node lives the row's own 7000 ms, as the client's end timer for the effect counts delay plus durationTime (`opcode.0x7f4.effect_time`), not to the last tick at 6000"
}

pub fn the_go_lists_ticking_rows_and_no_tick_is_logged_test() -> Nil {
  use <- owned_test.run(5000)
  let run = surge_run(answer: landed(killed: 0))
  let assert [#(_, effects), ..] = run.steps
  let assert [go] = support.frames_of(message_id: spell_go.message_id, effects:)
  let assert Ok(decoded) = spell_go.decode(go.body)
  let assert [target] = decoded.targets
  assert target.unit_id == 10
  assert target.effects
    == [
      SpellEffectInfo(
        spell4_effects_id: 96_125,
        instance_id: 1,
        delay_ms: 0,
        lifetime_ms: 0,
        result: spell_effect_result.Bit(SpellEffectBit(unread_2: 0)),
      ),
    ]
    as "the go lists the periodic row on the unit it hit as a bit, with no description: the ticks carry the damage"
  assert list.flat_map(run.steps, fn(step) {
      support.frames_of(message_id: combat_log.message_id, effects: step.1)
    })
    == []
    as "neither the go nor a tick writes a 0x247: the client logs each tick from its 0x7f8's description"
  assert list.length(all_ticks(run:)) == 3
}

pub fn the_finish_follows_the_last_tick_test() -> Nil {
  use <- owned_test.run(5000)
  let struck = [hit_ticking(unit_id: 10, ticking: surge_ticking())]
  let answer = fn(at, asked) {
    case at < 7000 {
      True -> landed(killed: 0)(at, asked)
      False -> Held
    }
  }
  let run =
    pressed(
      plans: support.plans_of([surge()]),
      caster: support.caster(),
      struck:,
      answer:,
    )
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 20_000, struck:, answer:)
    }
  assert list.map(all_ticks(run:), fn(tick) { tick.0 }) == [3000, 5000]
    as "ticks 1 and 2 land 2000 and 4000 ms after the go"
  let assert [last] = run.held as "tick 3's strike is asked at 7000 and held"
  assert last.tick == 3
  assert list.flat_map(run.steps, fn(step) {
      support.frames_of(message_id: spell_finished.message_id, effects: step.1)
    })
    == []
    as "the node's end at 7000 waits while tick 3's round is open: no 0x7fe"
  let closed =
    stepped(
      run:,
      at: 7100,
      taken: cast.ticked(
        cast: run.state,
        caster: support.caster(),
        now: support.at(ms: 7100),
        asked: last,
        struck: Some(tick_hit(asked: last, killed: 0)),
      ),
    )
  let assert Ok(#(_, effects)) = list.last(closed.steps)
  assert ids(effects:)
    == [spell_effect_tick.message_id, spell_finished.message_id]
    as "tick 3's close writes its 0x7f8, then the cast's 0x7fe, the last frame of the cast"
  no_tick_after_finish(run: closed)
}

/// Spell4Effects 82888 (table_rows -- Spell4Effects spellId=38514): delayTime 1000,
/// tickTime 1000, durationTime 4000, four whole ticks, at 2000, 3000, 4000 and 5000 ms
/// after the go.
fn atomic_surge_ticking() -> List(spell_area.TickingDamage) {
  [
    TickingDamage(
      damage: DamageEffect(
        ..surge_blow(),
        effect_id: Spell4EffectsId(82_888),
        delay_ms: 1000,
      ),
      schedule: Schedule(
        delay_ms: 1000,
        tick_ms: 1000,
        duration_ms: 4000,
        count: Ticks(4),
      ),
    ),
  ]
}

/// The planted spell with spell 38514's propertyFlags bit 0x2000, so its node lasts
/// max(delay, durationTime): 4000 ms for row 82888 (`0x140568540`).
fn longer_time_spell() -> Spell {
  spell_plan.Spell(..surge(), longer_of_delay_and_duration: True)
}

/// A press of the 0x2000 spell whose go hits creature 10 with row 82888, its tick
/// strikes answered by `answer`, run to `until_ms`.
fn atomic_surge_run(
  answer answer: fn(Int, cast_state.TickAsked) -> Answer,
  until_ms until_ms: Int,
) -> Run {
  surge_ran(
    spell: longer_time_spell(),
    ticking: atomic_surge_ticking(),
    answer:,
    until_ms:,
  )
}

/// The step that writes the cast's 0x7fe, which there is one of.
fn finish_step(run run: Run) -> #(Int, List(Effect)) {
  let assert [finish] =
    list.filter(run.steps, fn(step) {
      list.contains(ids(effects: step.1), spell_finished.message_id)
    })
    as "the cast finishes once"
  finish
}

fn ticks_and_finish(effects effects: List(Effect)) -> List(Int) {
  list.filter(ids(effects:), fn(id) {
    id == spell_effect_tick.message_id || id == spell_finished.message_id
  })
}

pub fn ticks_stop_at_the_node_life_of_a_spell_whose_life_is_its_longer_time_test() -> Nil {
  use <- owned_test.run(5000)
  let run = atomic_surge_run(answer: landed(killed: 0), until_ms: 20_000)
  assert list.map(all_ticks(run:), fn(tick) { tick.0 }) == [3000, 4000, 5000]
    as "ticks 1 to 3 land 2000, 3000 and 4000 ms after the go (delay 1000 plus each 1000 ms tick)"
  assert list.map(strikes_of(run:), fn(strike) { strike.2 }) == [1, 2, 3]
    as "tick 4, due 5000 ms after the go, is past the node's 4000 ms life and is never asked"
  let #(finished_at, effects) = finish_step(run:)
  assert finished_at == 5000
    as "the 0x7fe goes when the node's life ends, 4000 ms after the go"
  assert ticks_and_finish(effects:)
    == [spell_effect_tick.message_id, spell_finished.message_id]
    as "tick 3's 0x7f8 comes before the 0x7fe in the step the node ends"
  no_tick_after_finish(run:)
}

/// The damage row of Telekinetic Storm's shape (row 62036: tickTime 1000, flags bit 2, in the
/// aura of Spell4 32828), ticking until its aura's node ends, with the delay given: the
/// schedule is the one the area rule reads from the client's row (`spell_area.damage_row_of`),
/// not one written here.
fn open_damage_ticking(
  delay_ms delay_ms: Int,
) -> List(spell_area.TickingDamage) {
  let tables = fixture_tables.shared()
  let assert Ok(spell_area.Periodic(effect: read)) =
    spell_area.damage_row_of(
      tables:,
      spell4_id: 32_828,
      effect: spell4_effects.Spell4Effects(
        ..spell_tables.effect_row_in(tables:, id: 62_036),
        delay_time: delay_ms,
      ),
    )
    as "the area rule reads row 62036 as a periodic damage row"
  [
    TickingDamage(
      damage: DamageEffect(..surge_blow(), delay_ms:),
      schedule: read.schedule,
    ),
  ]
}

/// A press of an aura of 7000 ms (`Spell4.spellDuration`, `0x1407180c0`) whose go hits creature
/// 10 with the open damage row of this delay, run to `until_ms`.
fn open_damage_run(delay_ms delay_ms: Int, until_ms until_ms: Int) -> Run {
  surge_ran(
    spell: spell_plan.Spell(..surge(), aura_ms: Some(7000)),
    ticking: open_damage_ticking(delay_ms:),
    answer: landed(killed: 0),
    until_ms:,
  )
}

pub fn an_until_removed_damage_row_in_an_aura_ticks_to_the_auras_end_and_the_node_end_follows_the_last_tick_test() -> Nil {
  use <- owned_test.run(60_000)
  // The tick times are the server's marked guess (ticking.gaps): tick k lands delay plus k
  // times tickTime after the go, and a tick at the aura's end millisecond is kept.
  let storm = open_damage_run(delay_ms: 1000, until_ms: 20_000)
  assert list.map(all_ticks(run: storm), fn(tick) { tick.0 })
    == [
      press_ms + 2000,
      press_ms + 3000,
      press_ms + 4000,
      press_ms + 5000,
      press_ms + 6000,
      press_ms + 7000,
    ]
    as "row 62036 (delay 1000, tick 1000) in a 7000 ms aura: six ticks, at 2000 to 7000 after the go, none after the aura's end"
  let #(finished_at, effects) = finish_step(run: storm)
  assert finished_at == press_ms + 7000
    as "the node ends with the aura, 7000 ms after the cast's start"
  assert ticks_and_finish(effects:)
    == [spell_effect_tick.message_id, spell_finished.message_id]
    as "the last tick's 0x7f8 comes before the 0x7fe in the step the node ends"
  no_tick_after_finish(run: storm)
  let undelayed = open_damage_run(delay_ms: 0, until_ms: 20_000)
  assert list.map(all_ticks(run: undelayed), fn(tick) { tick.0 })
    == [
      press_ms + 1000,
      press_ms + 2000,
      press_ms + 3000,
      press_ms + 4000,
      press_ms + 5000,
      press_ms + 6000,
      press_ms + 7000,
    ]
    as "a row of delay 0 in the same aura: seven ticks, at 1000 to 7000 after the go"
  // The node's end timer fires 3000 ms late: each tick due within the aura lands, in order,
  // and none past its end.
  let early = open_damage_run(delay_ms: 1000, until_ms: press_ms + 5500)
  let assert Ok(#(_, last_early)) = list.last(early.steps)
  let assert [_, #(node_end, _)] = support.started_timers(effects: last_early)
    as "the tick that lands last arms the next tick and the node's end"
  let #(state, raw) =
    support.fired_raw_as(
      caster: support.caster(),
      state: early.state,
      timer: node_end,
      at: press_ms + 10_000,
    )
  let #(state, late_effects, _) =
    settled(
      caster: support.caster(),
      state:,
      effects: raw,
      at: press_ms + 10_000,
      struck: [
        hit_ticking(unit_id: 10, ticking: open_damage_ticking(delay_ms: 1000)),
      ],
      answer: landed(killed: 0),
    )
  let late =
    Run(
      ..early,
      state:,
      steps: list.append(early.steps, [#(press_ms + 10_000, late_effects)]),
    )
  assert list.map(strikes_of(run: late), fn(strike) { strike.2 })
    == [1, 2, 3, 4, 5, 6]
    as "the late node end fires the tick due within the aura and no seventh"
  assert ticks_and_finish(effects: late_effects)
    |> list.last
    == Ok(spell_finished.message_id)
    as "the 0x7fe is the late step's last tick-or-finish frame"
  no_tick_after_finish(run: late)
}

pub fn a_late_node_end_sends_no_tick_past_the_node_life_test() -> Nil {
  use <- owned_test.run(5000)
  let run = atomic_surge_run(answer: landed(killed: 0), until_ms: 4999)
  let assert Ok(#(4000, tick_2_effects)) = list.last(run.steps)
  let assert [#(_, 1000), #(node_end, 1000)] =
    support.started_timers(effects: tick_2_effects)
    as "tick 2, 3000 ms after the go, arms tick 3 and starts the node's end again, both 1000 ms on"
  let #(state, raw) =
    support.fired_raw_as(
      caster: support.caster(),
      state: run.state,
      timer: node_end,
      at: 6000,
    )
  let #(state, effects, _) =
    settled(
      caster: support.caster(),
      state:,
      effects: raw,
      at: 6000,
      struck: [hit_ticking(unit_id: 10, ticking: atomic_surge_ticking())],
      answer: landed(killed: 0),
    )
  let late =
    Run(..run, state:, steps: list.append(run.steps, [#(6000, effects)]))
  assert list.map(strikes_of(run: late), fn(strike) { strike.2 }) == [1, 2, 3]
    as "the node's end, due 4000 ms after the go and handled 1000 ms late, fires tick 3, which was due within the node's life, and not tick 4, due 5000 ms after the go, past it"
  assert list.map(all_ticks(run: late), fn(tick) { tick.0 })
    == [3000, 4000, 6000]
  assert ticks_and_finish(effects:)
    == [spell_effect_tick.message_id, spell_finished.message_id]
    as "tick 3's 0x7f8, then the 0x7fe, and no fourth tick"
  no_tick_after_finish(run: late)
  // A periodic Proxy row of the same schedule in the same spell starts its child at each tick
  // the node's life holds, the late firing included, and the 0x7fe follows the last child.
  let proxy =
    spell_plan.Spell(
      ..proxy_spell(schedule: atomic_proxy()),
      longer_of_delay_and_duration: True,
    )
  let early = proxy_run(spell: proxy, until_ms: 4999)
  let holder_id = support.pressed_id(effects: { first_step(run: early) }.1)
  let assert [_, #(proxy_node_end, _)] =
    support.started_timers(effects: { first_step(run: early) }.1)
    as "the go starts the first tick's timer and the node's end"
  let #(state, raw) =
    support.fired_raw_as(
      caster: support.caster(),
      state: early.state,
      timer: proxy_node_end,
      at: 6000,
    )
  let #(state, proxy_late, _) =
    settled(
      caster: support.caster(),
      state:,
      effects: raw,
      at: 6000,
      struck: [],
      answer: held,
    )
  let late_proxy =
    Run(..early, state:, steps: list.append(early.steps, [#(6000, proxy_late)]))
  assert child_times(run: late_proxy) == [3000, 4000, 6000]
    as "the node's end, handled 1000 ms late, fires tick 3, which was due within the node's life, and not tick 4, due after it"
  assert children_started(effects: proxy_late) == [71_371]
  let assert Ok(last_frame) = list.last(support.writes(effects: proxy_late))
  assert last_frame.message_id == spell_finished.message_id
    && support.finished_cast_id(last_frame) == holder_id
    as "the holder's 0x7fe is the step's last frame, after the child"
  // An open row under an aura of 2500 ms started at the press: the go cuts it to the two
  // ticks the aura holds, so the node's end handled 3000 ms late starts no third child.
  let aura =
    spell_plan.Spell(
      ..proxy_spell(schedule: support.open_schedule(delay_ms: 0, tick_ms: 1000)),
      aura_ms: Some(2500),
    )
  let open_early = proxy_run(spell: aura, until_ms: 3400)
  let open_holder_id =
    support.pressed_id(effects: { first_step(run: open_early) }.1)
  let assert [#(_, 1000), #(open_node_end, 2500)] =
    support.started_timers(effects: { first_step(run: open_early) }.1)
    as "the go starts the first tick's timer and the node's end at the aura's end"
  let #(state, raw) =
    support.fired_raw_as(
      caster: support.caster(),
      state: open_early.state,
      timer: open_node_end,
      at: press_ms + 5500,
    )
  let #(state, open_late, _) =
    settled(
      caster: support.caster(),
      state:,
      effects: raw,
      at: press_ms + 5500,
      struck: [],
      answer: held,
    )
  let late_open =
    Run(
      ..open_early,
      state:,
      steps: list.append(open_early.steps, [#(press_ms + 5500, open_late)]),
    )
  assert child_times(run: late_open) == [press_ms + 1000, press_ms + 2000]
    as "the aura's end, handled 3000 ms late, starts no third child: the row was cut to two ticks at the go"
  assert children_started(effects: open_late) == []
  let assert Ok(open_last_frame) = list.last(support.writes(effects: open_late))
  assert open_last_frame.message_id == spell_finished.message_id
    && support.finished_cast_id(open_last_frame) == open_holder_id
    as "the late step writes the holder's 0x7fe"
}

pub fn a_node_kept_by_an_open_strike_round_sends_no_tick_past_its_life_test() -> Nil {
  use <- owned_test.run(5000)
  let answer = fn(at, asked) {
    case at < 5000 {
      True -> landed(killed: 0)(at, asked)
      False -> Held
    }
  }
  let run = atomic_surge_run(answer:, until_ms: 20_000)
  assert list.map(strikes_of(run:), fn(strike) { strike.2 }) == [1, 2, 3]
    as "while the open round keeps the node, tick 4, due 5000 ms after the go, is past the node's life and is never asked"
  let assert [last] = run.held
    as "tick 3's strike, asked when the node's life ends 4000 ms after the go, is held open"
  assert last.tick == 3
  assert list.flat_map(run.steps, fn(step) {
      support.due_of(effects: step.1, now_ms: step.0)
    })
    |> list.all(fn(due) { due.0 <= 5000 })
    as "no timer is armed past the node's life, 4000 ms after the go"
  let closed =
    stepped(
      run:,
      at: 5100,
      taken: cast.ticked(
        cast: run.state,
        caster: support.caster(),
        now: support.at(ms: 5100),
        asked: last,
        struck: Some(tick_hit(asked: last, killed: 0)),
      ),
    )
  let #(finished_at, effects) = finish_step(run: closed)
  assert finished_at == 5100
  assert ticks_and_finish(effects:)
    == [spell_effect_tick.message_id, spell_finished.message_id]
    as "tick 3's close writes its 0x7f8, then the cast's 0x7fe"
  no_tick_after_finish(run: closed)
}

pub fn only_a_hit_or_immune_unit_gets_ticks_test() -> Nil {
  use <- owned_test.run(5000)
  let struck = [
    hit_ticking(unit_id: 10, ticking: surge_ticking()),
    cast_state.Deflected(unit_id: 11),
    cast_state.Immune(
      unit_id: 12,
      unit: cast_state.HitCreature(life: 1),
      controls: [],
      armor_removed: 0,
      ticking: surge_ticking(),
    ),
  ]
  let run =
    pressed(
      plans: support.plans_of([surge()]),
      caster: support.caster(),
      struck:,
      answer: held,
    )
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 3000, struck:, answer: held)
    }
  assert list.map(run.held, fn(asked) { #(asked.unit_id, asked.life) })
    == [#(10, 3), #(12, 1)]
    as "the hit unit and the immune one each get their first tick, in the life the go struck; the deflected unit and the one the round left out get none"
}

pub fn a_later_go_restarts_the_schedule_test() -> Nil {
  use <- owned_test.run(5000)
  let twice = spell_plan.Spell(..surge(), phase_delays_ms: [0, 1000])
  let struck = [hit_ticking(unit_id: 10, ticking: surge_ticking())]
  let answer = landed(killed: 0)
  let run =
    pressed(
      plans: support.plans_of([twice]),
      caster: support.caster(),
      struck:,
      answer:,
    )
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 20_000, struck:, answer:)
    }
  assert strikes_of(run:) == [#(4000, 2, 1), #(6000, 2, 2), #(8000, 2, 3)]
    as "the second go at 2000 cancels the first go's tick and counts the schedule again from itself, as the client sets its node again (`opcode.0x7f4.effect_time`)"
  no_tick_after_finish(run:)
  // The first go's tick 1, at 3000, is held open past the second go at 4000.
  let later = spell_plan.Spell(..surge(), phase_delays_ms: [0, 3000])
  let answer = fn(at, asked) {
    case at {
      3000 -> Held
      _ -> landed(killed: 0)(at, asked)
    }
  }
  let open =
    pressed(
      plans: support.plans_of([later]),
      caster: support.caster(),
      struck:,
      answer:,
    )
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 4500, struck:, answer:)
    }
  let assert [first_round] = open.held
  assert #(first_round.go, first_round.tick) == #(1, 1)
  let assert Ok(#(4000, second_go)) = list.last(open.steps)
  let assert [#(second_tick, 2000), ..] =
    support.started_timers(effects: second_go)
    as "the second go arms its own tick 1, 2000 ms on"
  let #(_, shown) =
    cast.ticked(
      cast: open.state,
      caster: support.caster(),
      now: support.at(ms: 4500),
      asked: first_round,
      struck: Some(tick_hit(asked: first_round, killed: 0)),
    )
  assert list.map(ticks_of(effects: shown), fn(tick) {
      #(tick.spell4_effects_id, tick.unit_id)
    })
    == [#(96_125, 10)]
    as "the first go's round closing after the second go still writes its 0x7f8: the creature took the damage and its health news goes out"
  let #(_, killing) =
    cast.ticked(
      cast: open.state,
      caster: support.caster(),
      now: support.at(ms: 4500),
      asked: first_round,
      struck: Some(tick_hit(asked: first_round, killed: 1)),
    )
  assert list.length(ticks_of(effects: killing)) == 1
  assert list.contains(support.cancelled_timers(effects: killing), second_tick)
    as "and a killing one drops the unit's ticks, the second go's among them"
  // An open row on the caster: the later go, 500 ms after the first, arms it again from its
  // own time and cancels the first go's timer, so one timer is armed and no child comes at the
  // first go's tick 1, due at 2000.
  let open_twice =
    spell_plan.Spell(
      ..proxy_spell(schedule: support.open_schedule(delay_ms: 0, tick_ms: 1000)),
      phase_delays_ms: [0, 500],
    )
  assert support.tick_timers(
      state: proxy_run(spell: open_twice, until_ms: 1600).state,
    )
    == 1
    as "right after the second go the first go's timer is cancelled: one timer"
  let open_run = proxy_run(spell: open_twice, until_ms: 5500)
  assert child_times(run: open_run) == [2500, 3500, 4500, 5500]
    as "the second go at 1500 counts the open schedule again from itself"
  assert support.tick_timers(state: open_run.state) == 1
    as "one timer for the open row, the first go's cancelled"
}

pub fn a_dropped_node_stops_its_ticks_test() -> Nil {
  use <- owned_test.run(5000)
  let capped = spell_plan.Spell(..surge(), stack: lasting_stack_of_one())
  let plans = support.plans_of([capped])
  let struck = [hit_ticking(unit_id: 10, ticking: surge_ticking())]
  let answer = landed(killed: 0)
  let first = pressed(plans:, caster: support.caster(), struck:, answer:)
  let assert [#(_, first_effects)] = first.steps
  let first_id = support.pressed_id(effects: first_effects)
  let assert [#(first_tick, 2000), ..] =
    support.started_timers(effects: first_effects)
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state: first.state,
      caster: support.caster(),
      bag_index: bag_of_base_3,
      target: 0,
      at: 1500,
    )
  let #(state, second_effects, _) =
    settled(
      caster: support.caster(),
      state:,
      effects: raw,
      at: 1500,
      struck:,
      answer:,
    )
  let second_id = support.pressed_id(effects: second_effects)
  // The creature's ledger (not the caster) decides the push-off and tells the caster which of
  // its casts were replaced; the cast rule drops those nodes and their tick timers.
  let #(state, pushed_effects) =
    cast.pushed_off(
      cast: state,
      now: support.at(ms: 1500),
      pushed: strike_tell.Pushed(unit_id: 10, life: 3, cast_ids: [first_id]),
    )
  let second_effects = list.append(second_effects, pushed_effects)
  assert list.contains(
    support.cancelled_timers(effects: second_effects),
    first_tick,
  )
    as "the creature's ledger pushes the first cast off the creature at the stack's cap, and the first cast's tick timer is cancelled with its node"
  let run =
    ran(
      caster: support.caster(),
      run: Run(
        state:,
        steps: [#(1500, second_effects)],
        pending: pending_after(
          pending: first.pending,
          effects: second_effects,
          at: 1500,
        ),
        held: [],
      ),
      until_ms: 20_000,
      struck:,
      answer:,
    )
  assert list.map(all_ticks(run:), fn(tick) { { tick.1 }.cast_id })
    == [second_id, second_id, second_id]
    as "every later 0x7f8 is the second cast's"
  assert first_id != second_id
  no_tick_after_finish(run:)
  // A periodic Proxy row on the caster's node ends the same way: the second cast pushes the
  // first off the caster at the stack's cap and the first's tick timer is cancelled, so only
  // the second cast's three children start.
  let proxied =
    spell_plan.Spell(
      ..proxy_spell(schedule: every_two_seconds()),
      stack: lasting_stack_of_one(),
    )
  let proxy_plans = support.plans_of([proxied])
  let proxy_first =
    pressed(
      plans: proxy_plans,
      caster: support.caster(),
      struck: [],
      answer: held,
    )
  let assert [#(_, proxy_first_effects)] = proxy_first.steps
  let assert [#(proxy_first_tick, 2000), ..] =
    support.started_timers(effects: proxy_first_effects)
  let #(state, raw) =
    support.pressed_raw_in(
      plans: proxy_plans,
      state: proxy_first.state,
      caster: support.caster(),
      bag_index: bag_of_base_3,
      target: 0,
      at: 1500,
    )
  let #(state, proxy_second_effects, _) =
    settled(
      caster: support.caster(),
      state:,
      effects: raw,
      at: 1500,
      struck: [],
      answer: held,
    )
  assert list.contains(
    support.cancelled_timers(effects: proxy_second_effects),
    proxy_first_tick,
  )
    as "the second cast pushes the first off the caster, and the first cast's tick timer is cancelled with its node"
  let second_cast_run =
    ran(
      caster: support.caster(),
      run: Run(
        state:,
        steps: [#(1500, proxy_second_effects)],
        pending: pending_after(
          pending: proxy_first.pending,
          effects: proxy_second_effects,
          at: 1500,
        ),
        held: [],
      ),
      until_ms: 20_000,
      struck: [],
      answer: held,
    )
  assert child_times(run: second_cast_run) == [3500, 5500, 7500]
    as "every child is the second cast's: a tick every 2000 ms from its press at 1500"
  // A Proxy row aimed at the area ticks on the cast's primary target, the caster, and goes
  // with that node: the second cast pushes the first off the caster at the stack's cap, the
  // first cast's tick timer is cancelled, and only the second cast asks for units.
  let area_plans =
    support.plans_of([
      spell_plan.Spell(
        ..area_proxy_spell(schedule: every_two_seconds()),
        stack: lasting_stack_of_one(),
      ),
    ])
  let area_first =
    pressed(
      plans: area_plans,
      caster: support.caster(),
      struck: [],
      answer: held,
    )
  let assert [#(_, area_first_effects)] = area_first.steps
  let assert [#(area_first_tick, 2000), ..] =
    support.started_timers(effects: area_first_effects)
  let #(state, raw) =
    support.pressed_raw_in(
      plans: area_plans,
      state: area_first.state,
      caster: support.caster(),
      bag_index: bag_of_base_3,
      target: 0,
      at: 1500,
    )
  let #(state, area_second_effects, _) =
    settled(
      caster: support.caster(),
      state:,
      effects: raw,
      at: 1500,
      struck: [],
      answer: held,
    )
  assert list.contains(
    support.cancelled_timers(effects: area_second_effects),
    area_first_tick,
  )
    as "the area row's tick timer is cancelled with the node it rides on"
  let area_second_run =
    ran(
      caster: support.caster(),
      run: Run(
        state:,
        steps: [#(1500, area_second_effects)],
        pending: pending_after(
          pending: area_first.pending,
          effects: area_second_effects,
          at: 1500,
        ),
        held: [],
      ),
      until_ms: 20_000,
      struck: [],
      answer: held,
    )
  let area_second_id = support.pressed_id(effects: area_second_effects)
  assert list.map(proxy_asks(run: area_second_run), fn(asked) {
      #(asked.cast_id, asked.tick)
    })
    == [#(area_second_id, 1), #(area_second_id, 2), #(area_second_id, 3)]
    as "every ask is the second cast's: a tick every 2000 ms from its press at 1500, three of them"
  // An open row on the caster ends the same way: the second cast pushes the first off at the
  // stack's cap, and only the second cast's open row ticks.
  let open_capped =
    spell_plan.Spell(
      ..proxy_spell(schedule: support.open_schedule(delay_ms: 0, tick_ms: 2000)),
      stack: lasting_stack_of_one(),
    )
  let open_plans = support.plans_of([open_capped])
  let open_first =
    pressed(
      plans: open_plans,
      caster: support.caster(),
      struck: [],
      answer: held,
    )
  let assert [#(_, open_first_effects)] = open_first.steps
  let assert [#(open_first_tick, 2000)] =
    support.started_timers(effects: open_first_effects)
    as "the open row has one timer and no node's end"
  let #(state, raw) =
    support.pressed_raw_in(
      plans: open_plans,
      state: open_first.state,
      caster: support.caster(),
      bag_index: bag_of_base_3,
      target: 0,
      at: 1500,
    )
  let #(state, open_second_effects, _) =
    settled(
      caster: support.caster(),
      state:,
      effects: raw,
      at: 1500,
      struck: [],
      answer: held,
    )
  assert list.contains(
    support.cancelled_timers(effects: open_second_effects),
    open_first_tick,
  )
    as "the second cast pushes the first off the caster at the cap, and the open row's timer is cancelled with its node"
  let open_run =
    ran(
      caster: support.caster(),
      run: Run(
        state:,
        steps: [#(1500, open_second_effects)],
        pending: pending_after(
          pending: open_first.pending,
          effects: open_second_effects,
          at: 1500,
        ),
        held: [],
      ),
      until_ms: 8000,
      struck: [],
      answer: held,
    )
  assert child_times(run: open_run) == [3500, 5500, 7500]
    as "every child is the second cast's: the first cast's open row is forgotten"
  assert support.tick_timers(state: open_run.state) == 1
    as "one timer, the second cast's"
  // A node dropped on one unit drops the open row on that unit alone: the cast holds an open
  // row on the caster and a damage row on the creature 10.
  let mixed =
    support.with_effects(spell: surge(), kinds: [
      spell_plan.ProxyEffect(proxy_row_of(
        effect_id: 121_345,
        schedule: support.open_schedule(delay_ms: 0, tick_ms: 2000),
      )),
    ])
  let both =
    pressed(
      plans: support.plans_of([mixed]),
      caster: support.caster(),
      struck:,
      answer:,
    )
  let both_id = support.pressed_id(effects: { first_step(run: both) }.1)
  assert support.tick_timers_on(state: both.state, unit_id: 7) == 1
    && support.tick_timers_on(state: both.state, unit_id: 10) == 1
    as "the go armed the open row on the caster and the damage row on the creature"
  let #(creature_dropped, creature_cancels) =
    cast_tick.ticks_dropped(cast: both.state, cast_id: both_id, unit_id: 10)
  assert list.length(creature_cancels) == 1
    && support.tick_timers_on(state: creature_dropped, unit_id: 7) == 1
    && support.tick_timers_on(state: creature_dropped, unit_id: 10) == 0
    as "dropping the creature's node cancels its row's timer and leaves the caster's open row"
  let #(caster_dropped, caster_cancels) =
    cast_tick.ticks_dropped(cast: both.state, cast_id: both_id, unit_id: 7)
  assert list.length(caster_cancels) == 1
    && support.tick_timers_on(state: caster_dropped, unit_id: 7) == 0
    && support.tick_timers_on(state: caster_dropped, unit_id: 10) == 1
    as "dropping the caster's node cancels the open row's timer and leaves the creature's row"
  let assert Ok(holder) =
    cast_state.holder_of(cast: caster_dropped, cast_id: both_id)
  assert dict.size(holder.ticking) == 1
    && !dict.has_key(
      holder.ticking,
      cast_state.tick_key(unit_id: 7, effect_id: Spell4EffectsId(121_345)),
    )
    as "the open row is forgotten, not only its timer"
}

pub fn a_dead_target_gets_no_more_ticks_test() -> Nil {
  use <- owned_test.run(5000)
  let killing = surge_run(answer: landed(killed: 1))
  let assert [#(3000, tick)] = all_ticks(run: killing)
    as "the killing tick's 0x7f8 is written, and no tick follows it"
  assert list.map(tick.descriptions, fn(description) { description.killed })
    == [1]
  assert list.map(strikes_of(run: killing), fn(strike) { strike.0 }) == [3000]
    as "no later tick is asked of the dead creature"
  no_tick_after_finish(run: killing)
  let refused = surge_run(answer: fn(_, _) { Answered(struck: None) })
  assert all_ticks(run: refused) == []
    as "a tick the creature refuses writes nothing"
  assert list.map(strikes_of(run: refused), fn(strike) { strike.0 }) == [3000]
    as "and the unit's ticks stop"
}

pub fn ticks_due_together_go_in_key_order_test() -> Nil {
  use <- owned_test.run(5000)
  // A second row of the same schedule, planted beside Paralytic Surge's: the row ids
  // order the ticks of one unit.
  let other = DamageEffect(..surge_blow(), effect_id: Spell4EffectsId(96_126))
  let struck = [
    hit_ticking(unit_id: 10, ticking: [
      TickingDamage(damage: other, schedule: every_two_seconds()),
      TickingDamage(damage: surge_blow(), schedule: every_two_seconds()),
    ]),
  ]
  let run =
    pressed(
      plans: support.plans_of([surge()]),
      caster: support.caster(),
      struck:,
      answer: held,
    )
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 3000, struck:, answer: held)
    }
  let assert [_, #(3000, effects)] = run.steps
    as "both rows' first ticks fire in one step"
  assert list.map(support.tick_strikes(effects:), fn(asked) {
      asked.effect_id.value
    })
    == [96_125, 96_126]
    as "in row id order"
  let healing = heal_run(rows: [health_heal(schedule: every_two_seconds())])
  let assert Ok(#(7000, last)) = list.last(healing.steps)
  assert ids(effects: last)
    == [spell_effect_tick.message_id, spell_finished.message_id]
    as "a tick due with the node's end fires first in the same step, and the 0x7fe follows it"
  no_tick_after_finish(run: healing)
  // A connection fallen behind: only the node's end fires, at 7000, with all three
  // ticks overdue.
  let #(state, raw) =
    support.pressed_raw_in(
      plans: support.plans_of([
        support.with_effects(spell: surge(), kinds: [
          spell_plan.HealEffect(health_heal(schedule: every_two_seconds())),
        ]),
      ]),
      state: cast_state.new(),
      caster: healing_caster(),
      bag_index: bag_of_base_3,
      target: 0,
      at: press_ms,
    )
  let #(state, go, _) =
    settled(
      caster: healing_caster(),
      state:,
      effects: raw,
      at: press_ms,
      struck: [],
      answer: held,
    )
  let assert [_, #(nodes_end, 6000)] = support.started_timers(effects: go)
  let #(_, late) =
    support.fired_raw_as(
      caster: healing_caster(),
      state:,
      timer: nodes_end,
      at: 7000,
    )
  assert ids(effects: late)
    == [
      spell_effect_tick.message_id,
      spell_effect_tick.message_id,
      spell_effect_tick.message_id,
      spell_finished.message_id,
    ]
    as "every tick due at the node's end fires before it, each of the row's three overdue ticks, then the 0x7fe"
  assert support.started_timers(effects: late) == []
    as "and no tick is armed after the last"
  // A heal row (62019) and a Proxy row of the same schedule on the caster: the first ticks
  // due together fire in row id order, whichever kind the row is.
  let first_tick_frames = fn(proxy_id, proxy_schedule) {
    let spell =
      support.with_effects(spell: surge(), kinds: [
        spell_plan.HealEffect(health_heal(schedule: every_two_seconds())),
        spell_plan.ProxyEffect(proxy_row_of(
          effect_id: proxy_id,
          schedule: proxy_schedule,
        )),
      ])
    let run =
      pressed(
        plans: support.plans_of([spell]),
        caster: healing_caster(),
        struck: [],
        answer: held,
      )
      |> fn(run) {
        ran(
          caster: healing_caster(),
          run:,
          until_ms: 3000,
          struck: [],
          answer: held,
        )
      }
    let assert Ok(#(3000, effects)) = list.last(run.steps)
    list.filter(ids(effects:), fn(id) {
      id == spell_effect_tick.message_id || id == spell_started.message_id
    })
  }
  assert first_tick_frames(61_000, every_two_seconds())
    == [spell_started.message_id, spell_effect_tick.message_id]
    as "a Proxy row with an id below the heal's 62019 casts its child before the heal tick's 0x7f8"
  assert first_tick_frames(63_000, every_two_seconds())
    == [spell_effect_tick.message_id, spell_started.message_id]
    as "one above it casts after"
  let open_row = support.open_schedule(delay_ms: 0, tick_ms: 2000)
  assert first_tick_frames(61_000, open_row)
    == [spell_started.message_id, spell_effect_tick.message_id]
    as "an open Proxy row orders by its id among the rows as a finite one does: below the heal's, first"
  assert first_tick_frames(63_000, open_row)
    == [spell_effect_tick.message_id, spell_started.message_id]
    as "above the heal's, after"
  // An area Proxy row beside a heal row on the caster and a damage row on creature 10: the
  // area row ticks on the caster, the cast's primary target, so its ask comes in the caster's
  // unit order and by row id among the caster's rows, before the creature's strike.
  let marks_with_area_row = fn(proxy_id) {
    let struck = [hit_ticking(unit_id: 10, ticking: surge_ticking())]
    let spell =
      support.with_effects(spell: surge(), kinds: [
        spell_plan.HealEffect(health_heal(schedule: every_two_seconds())),
        spell_plan.ProxyEffect(area_proxy_row_of(
          effect_id: proxy_id,
          schedule: every_two_seconds(),
        )),
      ])
    let run =
      pressed(
        plans: support.plans_of([spell]),
        caster: healing_caster(),
        struck:,
        answer: held,
      )
      |> fn(run) {
        ran(
          caster: healing_caster(),
          run:,
          until_ms: 3000,
          struck:,
          answer: held,
        )
      }
    let assert Ok(#(3000, effects)) = list.last(run.steps)
    tick_marks(effects:)
  }
  assert marks_with_area_row(61_000)
    == ["find 7 61000", "heal tick", "strike 10 96125"]
    as "the area row of an id below the heal's asks before the heal tick, and the caster's rows come before creature 10's"
  assert marks_with_area_row(63_000)
    == ["heal tick", "find 7 63000", "strike 10 96125"]
    as "one above the heal's asks after it, still before the creature's strike"
}

pub fn a_tick_left_out_at_the_deadline_test() -> Nil {
  use <- owned_test.run(5000)
  let answer = fn(at, asked) {
    case at < 7000 {
      True -> landed(killed: 0)(at, asked)
      False -> Held
    }
  }
  let struck = [hit_ticking(unit_id: 10, ticking: surge_ticking())]
  let run =
    pressed(
      plans: support.plans_of([surge()]),
      caster: support.caster(),
      struck:,
      answer:,
    )
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 20_000, struck:, answer:)
    }
  let assert [last] = run.held
  let closed =
    stepped(
      run:,
      at: 8000,
      taken: cast.ticked(
        cast: run.state,
        caster: support.caster(),
        now: support.at(ms: 8000),
        asked: last,
        struck: None,
      ),
    )
  let assert Ok(#(_, effects)) = list.last(closed.steps)
  assert ids(effects:) == [spell_finished.message_id]
    as "the round left out at its deadline writes no 0x7f8, and the node it held ends with the cast's 0x7fe"
  let first =
    pressed(
      plans: support.plans_of([surge()]),
      caster: support.caster(),
      struck:,
      answer: held,
    )
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 3000, struck:, answer: held)
    }
  let assert [round] = first.held
  assert round.tick == 1
  let left_out =
    stepped(
      run: first,
      at: 4000,
      taken: cast.ticked(
        cast: first.state,
        caster: support.caster(),
        now: support.at(ms: 4000),
        asked: round,
        struck: None,
      ),
    )
  let assert Ok(#(_, effects)) = list.last(left_out.steps)
  assert ids(effects:) == [spell_finished.message_id]
    as "tick 1 of 3 left out at its deadline stops the unit's ticks and releases its node at once: the cast's 0x7fe goes then, not at the node's end at 7000"
  assert left_out.pending == []
    as "with the next tick's timer and the node's end cancelled"
}

pub fn a_removed_unit_writes_no_tick_test() -> Nil {
  use <- owned_test.run(5000)
  let struck = [hit_ticking(unit_id: 10, ticking: surge_ticking())]
  let run =
    pressed(
      plans: support.plans_of([surge()]),
      caster: support.caster(),
      struck:,
      answer: held,
    )
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 3000, struck:, answer: held)
    }
  let assert [first] = run.held
  let removed =
    stepped(
      run:,
      at: 3200,
      taken: cast_proc.unit_removed(cast: run.state, unit_id: 10, now_ms: 3200),
    )
  assert removed.pending == []
    as "the removal drops the unit's node and cancels its next tick"
  let #(_, late) =
    cast.ticked(
      cast: removed.state,
      caster: support.caster(),
      now: support.at(ms: 3300),
      asked: first,
      struck: Some(tick_hit(asked: first, killed: 0)),
    )
  assert support.writes(effects: late) == []
    as "the tick whose round closes after the removal writes no 0x7f8"
  assert ticks_told(effects: late) == [] as "and tells the map none of it"
}

pub fn a_restarted_creature_refuses_the_old_lifes_tick_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature's refusal of a tell for an old life reaches the cast as a round with
  // no answer for the unit (genesis_prime/unit/spell/strike `Ticked` with none).
  let answer = fn(at, asked) {
    case at {
      3000 -> landed(killed: 0)(at, asked)
      _ -> Answered(struck: None)
    }
  }
  let run = surge_run(answer:)
  assert list.map(strikes_of(run:), fn(strike) { strike.0 }) == [3000, 5000]
    as "the refused tick at 5000 is the unit's last"
  assert list.map(all_ticks(run:), fn(tick) { tick.0 }) == [3000]
  assert list.filter_map(run.steps, fn(step) {
      case
        support.frames_of(
          message_id: spell_finished.message_id,
          effects: step.1,
        )
      {
        [] -> Error(Nil)
        [_, ..] -> Ok(step.0)
      }
    })
    == [5000]
    as "the refused tick releases the unit's node at once: the cast's 0x7fe goes at 5000, not at the node's end at 7000"
}

pub fn a_dead_caster_ends_its_ticks_test() -> Nil {
  use <- owned_test.run(5000)
  // A periodic Proxy aimed at the area: a tick that finds the caster dead asks for no units
  // (the child's caster condition refuses a dead caster), the ticks go on, and the caster's
  // death cancels the row's timers with the cast's.
  let area_run =
    proxy_run(
      spell: area_proxy_spell(schedule: every_two_seconds()),
      until_ms: 1500,
    )
  let assert [area_tick] =
    support.timers_matching(state: area_run.state, matching: fn(due) {
      case due {
        cast_state.Tick(..) -> True
        _ -> False
      }
    })
    as "the go armed the area row's first tick"
  let #(_, dead_tick) =
    support.fired_raw_as(
      caster: support.dead_caster(),
      state: area_run.state,
      timer: area_tick,
      at: 3000,
    )
  assert support.proxy_tick_asks(effects: dead_tick) == []
    as "a dead caster asks for no units"
  assert list.length(
      list.filter(support.logs(effects: dead_tick), fn(line) {
        string.contains(line.1, "caster that is dead")
      }),
    )
    == 1
    as "and the tick leaves its debug line"
  assert support.started_timers(effects: dead_tick) != []
    as "the next tick is armed"
  let #(_, area_dying) =
    cast.died(
      cast: area_run.state,
      caster: support.dead_caster(),
      now: support.at(ms: 3500),
    )
  let area_cancelled = support.cancelled_timers(effects: area_dying)
  assert area_run.pending != []
  assert list.all(area_run.pending, fn(pending) {
    list.contains(area_cancelled, pending.1)
  })
    as "the death cancels the area row's next tick and its node's end"
  let run = surge_run_until(until_ms: 3000)
  let #(_, effects) =
    cast.died(
      cast: run.state,
      caster: support.dead_caster(),
      now: support.at(ms: 3500),
    )
  assert list.contains(ids(effects:), spell_finished.message_id)
    as "the death writes the cast's 0x7fe"
  let cancelled = support.cancelled_timers(effects:)
  assert run.pending != []
  assert list.all(run.pending, fn(pending) {
    list.contains(cancelled, pending.1)
  })
    as "and cancels its next tick and its node's end, so no 0x7f8 follows"
  // The innate passive's cast is set aside by a death: its heal ticks go on, and one
  // that fires on the dead caster heals nothing.
  let passive =
    support.with_effects(
      spell: support.child(spell4_id: 250_020, base: 250_020),
      kinds: [
        spell_plan.HealEffect(
          health_heal(schedule: Schedule(
            delay_ms: 0,
            tick_ms: 1000,
            duration_ms: 3000,
            count: Ticks(3),
          )),
        ),
      ],
    )
  let plans = support.plans_of([passive])
  let #(state, raw) =
    support.standing_started(
      cast: cast_state.new(),
      caster: healing_caster(),
      plans:,
      base: Spell4BaseId(250_020),
      now: support.at(ms: press_ms),
    )
  let #(state, started, _) =
    settled(
      caster: healing_caster(),
      state:,
      effects: raw,
      at: press_ms,
      struck: [],
      answer: held,
    )
  let assert [#(tick_timer, 1000), ..] =
    support.started_timers(effects: started)
  let #(state, dying) =
    cast.died(
      cast: state,
      caster: cast_state.Caster(..healing_caster(), dead: True),
      now: support.at(ms: 1500),
    )
  assert !list.contains(support.cancelled_timers(effects: dying), tick_timer)
    as "the passive's tick survives the death"
  let #(_, fired) =
    support.fired_raw_as(
      caster: cast_state.Caster(..healing_caster(), dead: True),
      state:,
      timer: tick_timer,
      at: 2000,
    )
  assert ticks_of(effects: fired) == []
    as "a tick on the dead caster writes no 0x7f8"
  assert heals(effects: fired) == [] as "and heals nothing"
  assert list.map(support.started_timers(effects: fired), fn(started) {
      started.1
    })
    == [1000]
    as "and the next tick is armed"
  // A periodic Proxy's ticks end with the caster too.
  let finite_run =
    proxy_run(spell: proxy_spell(schedule: every_two_seconds()), until_ms: 3000)
  let #(_, proxy_dying) =
    cast.died(
      cast: finite_run.state,
      caster: support.dead_caster(),
      now: support.at(ms: 3500),
    )
  let proxy_cancelled = support.cancelled_timers(effects: proxy_dying)
  assert finite_run.pending != []
  assert list.all(finite_run.pending, fn(pending) {
    list.contains(proxy_cancelled, pending.1)
  })
    as "the death cancels the Proxy's next tick and its node's end, so no child follows"
  // An open row has no node's end to cancel, and its cast ends with the caster all the same.
  let open_run =
    proxy_run(
      spell: proxy_spell(schedule: support.open_schedule(
        delay_ms: 0,
        tick_ms: 2000,
      )),
      until_ms: 3000,
    )
  assert support.tick_timers(state: open_run.state) == 1
    as "the open row's next tick is armed"
  let #(open_dead, open_dying) =
    cast.died(
      cast: open_run.state,
      caster: support.dead_caster(),
      now: support.at(ms: 3500),
    )
  assert list.contains(ids(effects: open_dying), spell_finished.message_id)
    as "the death writes the open cast's 0x7fe: no node's end would"
  assert list.all(open_run.pending, fn(pending) {
    list.contains(support.cancelled_timers(effects: open_dying), pending.1)
  })
    as "and cancels the open row's next tick"
  assert dict.size(open_dead.lingering) + dict.size(open_dead.casts) == 0
    && dict.size(open_dead.timers) == 0
    as "nothing of the cast or its timers is left"
}

pub fn a_heal_tick_heals_the_caster_each_tick_test() -> Nil {
  use <- owned_test.run(5000)
  let schedule =
    Schedule(delay_ms: 0, tick_ms: 1000, duration_ms: 3000, count: Ticks(3))
  let run = heal_run(rows: [health_heal(schedule:)])
  let assert [#(_, go), ..ticks] = run.steps
  assert heals(effects: go) == [] as "the go heals nothing itself"
  let cast_id = support.pressed_id(effects: go)
  assert list.map(ticks, fn(step) {
      #(step.0, ticks_of(effects: step.1), heals(effects: step.1))
    })
    == list.map([2000, 3000, 4000], fn(at) {
      #(
        at,
        [
          SpellEffectTick(
            cast_id:,
            spell4_effects_id: 62_019,
            unit_id: 7,
            descriptions: [
              heal_description(amount: 121, kind: damage_type.Heal),
            ],
          ),
        ],
        [#(62_019, effect_kind.Health, 121)],
      )
    })
    as "each tick writes a 0x7f8 to the caster with the heal's description and heals it by Mind Over Body's 121 (see `healing_caster`)"
  let assert [#(_, first_tick), ..] = ticks
  assert first_written_before_heal(effects: first_tick)
    as "the 0x7f8 comes before the heal it shows"
  assert list.length(ticks_told(effects: first_tick)) == 1
    as "and the map is told each tick once"
  let shields = heal_run(rows: [shield_heal(schedule:)])
  let assert [_, #(_, first_shield), ..] = shields.steps
  assert list.map(ticks_of(effects: first_shield), fn(tick) {
      tick.descriptions
    })
    == [[heal_description(amount: 56, kind: damage_type.HealShields)]]
    as "a HealShields tick shows 0.125 of the 450 maximum shield, 56.25, rounded to 56"
  assert heals(effects: first_shield) == [#(210_834, effect_kind.Shield, 56)]
  let both = heal_run(rows: [shield_heal(schedule:), health_heal(schedule:)])
  let assert [_, #(_, first_both), ..] = both.steps
  assert list.map(ticks_of(effects: first_both), fn(tick) {
      tick.spell4_effects_id
    })
    == [62_019, 210_834]
    as "two heal rows due at once each write their 0x7f8, in row id order"
  assert list.map(heals(effects: first_both), fn(heal) { heal.0 })
    == [62_019, 210_834]
    as "and each heals once"
  // A second row of Mind Over Body's formula, planted beside it on the same vital.
  let twice =
    heal_run(rows: [
      health_heal(schedule:),
      health_heal_of(effect_id: 62_020, schedule:),
    ])
  let assert [_, #(_, first_twice), ..] = twice.steps
  assert list.map(ticks_of(effects: first_twice), fn(tick) {
      #(tick.spell4_effects_id, tick.descriptions)
    })
    == [
      #(62_019, [heal_description(amount: 121, kind: damage_type.Heal)]),
      #(62_020, [
        SpellDamageDescription(
          ..heal_description(amount: 121, kind: damage_type.Heal),
          overkill: 6,
        ),
      ]),
    ]
    as "two health ticks due at once: the first takes 121 of the 236 room (736 - 500), and the second reads the 115 left, so 6 of its 121 is overheal"
}

pub fn a_heal_tick_on_the_caster_rolls_its_critical_at_each_tick_test() -> Nil {
  use <- owned_test.run(5000)
  // The server's choice, marked a guess: each heal tick on the caster takes one roll of
  // its own, below the caster's crit chance 0.25 it is critical at severity 1.5, as a
  // heal of a go is.
  let schedule =
    Schedule(delay_ms: 0, tick_ms: 1000, duration_ms: 3000, count: Ticks(3))
  let run = heal_pressed(rows: [health_heal(schedule:)], struck: [])
  let fire = fn(run: Run, rolls) {
    let assert [#(due, timer), ..rest] = list.sort(run.pending, by_due)
    let #(state, effects) =
      support.fired_raw_rolling(
        caster: critical_caster(),
        state: run.state,
        timer:,
        at: due,
        heal_rolls: rolls,
      )
    #(
      Run(
        ..run,
        state:,
        pending: pending_after(pending: rest, effects:, at: due),
      ),
      effects,
    )
  }
  let #(run, first) = fire(run, [0.01])
  assert list.map(ticks_of(effects: first), fn(tick) { tick.descriptions })
    == [[critical_heal_description(amount: 182, kind: damage_type.Heal)]]
    as "the first tick's roll is below 0.25: its 0x7f8 shows Critical (1) of 121 x 1.5 = 182"
  assert heals_critical(effects: first) == [#(62_019, 182, True)]
    as "and it heals the caster by 182, marked critical"
  let #(run, second) = fire(run, [0.25])
  assert list.map(ticks_of(effects: second), fn(tick) { tick.descriptions })
    == [[heal_description(amount: 121, kind: damage_type.Heal)]]
    as "the second tick rolled 0.25, at the chance: a plain Hit (2) of 121"
  assert heals_critical(effects: second) == [#(62_019, 121, False)]
  let #(_, third) = fire(run, [])
  assert heals_critical(effects: third) == [#(62_019, 121, False)]
    as "a tick that took no roll heals plain"
  let both =
    heal_pressed(
      rows: [shield_heal(schedule:), health_heal(schedule:)],
      struck: [],
    )
  let #(_, first_both) = fire(both, [0.01, 0.9])
  assert heals_critical(effects: first_both)
    == [#(62_019, 182, True), #(210_834, 56, False)]
    as "two heal rows due at once take their rolls in row id order: 0.01 makes the health row (62019) critical, 0.9 leaves the shield row (210834) plain"
}

pub fn the_heal_rolls_a_timer_needs_are_the_caster_heal_ticks_due_with_it_test() -> Nil {
  use <- owned_test.run(5000)
  // The server's choice: the connection draws one roll for each heal tick on the caster
  // due when the timer fires, an upper bound as `cast_gate.rolls_needed` is.
  let schedule =
    Schedule(delay_ms: 0, tick_ms: 1000, duration_ms: 3000, count: Ticks(3))
  let needed = fn(run: Run, now_ms, caster) {
    let assert [#(_, timer), ..] = list.sort(run.pending, by_due)
    cast_tick.heal_rolls_needed(cast: run.state, timer:, caster:, now_ms:)
  }
  let one = heal_pressed(rows: [health_heal(schedule:)], struck: [])
  assert needed(one, 2000, 7) == 1
    as "the first tick of one heal row is due at 2000"
  assert needed(one, 1999, 7) == 0 as "no tick is due before it"
  assert needed(one, 4000, 7) == 3
    as "a timer that fires late takes the ticks at 2000, 3000 and 4000"
  assert needed(one, 2000, 8) == 0
    as "heal ticks on another unit's behalf take none"
  assert cast_tick.heal_rolls_needed(
      cast: one.state,
      timer: TimerId(999_999),
      caster: 7,
      now_ms: 2000,
    )
    == 0
    as "a timer that ticks no cast takes none"
  let two =
    heal_pressed(
      rows: [health_heal(schedule:), shield_heal(schedule:)],
      struck: [],
    )
  assert needed(two, 2000, 7) == 2 as "two heal rows due at once take two"
  let beside_damage =
    heal_pressed(rows: [health_heal(schedule:)], struck: [
      hit_ticking(unit_id: 10, ticking: surge_ticking()),
    ])
  assert needed(beside_damage, 3000, 7) == 2
    as "the heal ticks at 2000 and 3000 take two; the damage tick at 3000 on the creature takes none"
}

pub fn a_cancel_keeps_ticks_and_an_interrupt_ends_them_test() -> Nil {
  use <- owned_test.run(5000)
  let twice = spell_plan.Spell(..surge(), phase_delays_ms: [0, 1000])
  let plans = support.plans_of([twice])
  let struck = [hit_ticking(unit_id: 10, ticking: surge_ticking())]
  let answer = landed(killed: 0)
  let first = pressed(plans:, caster: support.caster(), struck:, answer:)
  let assert [#(_, press)] = first.steps
  let assert Ok(taken) =
    support.cancelled_in(
      plans:,
      state: first.state,
      cast_id: support.pressed_id(effects: press),
      reason: cast_result.from_value(11),
      bit: 1,
      at: 1500,
    )
  let run =
    stepped(run: first, at: 1500, taken:)
    |> fn(run) {
      ran(caster: support.caster(), run:, until_ms: 20_000, struck:, answer:)
    }
  assert list.map(all_ticks(run:), fn(tick) { tick.0 }) == [3000, 5000, 7000]
    as "a 0x801 after the first go keeps its ticks to the node's end"
  no_tick_after_finish(run:)
  let persisting =
    spell_plan.Spell(
      ..surge(),
      caster_persistence: Some(
        prerequisites.single(id: 903, condition: #(28, 1, 0, 0)),
      ),
    )
  let in_combat = support.caster_in_combat(in_combat: True)
  let kept =
    pressed(
      plans: support.plans_of([persisting]),
      caster: in_combat,
      struck:,
      answer:,
    )
    |> fn(run) {
      ran(caster: in_combat, run:, until_ms: 3000, struck:, answer:)
    }
  let ended =
    stepped(
      run: kept,
      at: 3500,
      taken: cast.persisted(
        cast: kept.state,
        caster: support.caster_in_combat(in_combat: False),
        now: support.at(ms: 3500),
        place_of: fn(_) { Error(Nil) },
      ),
    )
  let assert Ok(#(_, effects)) = list.last(ended.steps)
  assert list.first(ids(effects:)) == Ok(cast_result_failed_id())
    as "the persistence's end writes the cast's 0x7f9"
  assert ended.pending == []
    as "and cancels every tick timer of the cast, so no 0x7f8 follows"
  // A periodic Proxy row: a 0x801 after the first go keeps its ticks, a persistence's end
  // cancels them.
  let proxy_twice =
    spell_plan.Spell(
      ..proxy_spell(schedule: every_two_seconds()),
      phase_delays_ms: [
        0,
        1000,
      ],
    )
  let proxy_first =
    pressed(
      plans: support.plans_of([proxy_twice]),
      caster: support.caster(),
      struck: [],
      answer: held,
    )
  let assert [#(_, proxy_press)] = proxy_first.steps
  let assert Ok(proxy_taken) =
    support.cancelled_in(
      plans: support.plans_of([proxy_twice]),
      state: proxy_first.state,
      cast_id: support.pressed_id(effects: proxy_press),
      reason: cast_result.from_value(11),
      bit: 1,
      at: 1500,
    )
  let proxy_kept =
    stepped(run: proxy_first, at: 1500, taken: proxy_taken)
    |> fn(run) {
      ran(
        caster: support.caster(),
        run:,
        until_ms: 20_000,
        struck: [],
        answer: held,
      )
    }
  assert child_times(run: proxy_kept) == [3000, 5000, 7000]
    as "a 0x801 after the first go keeps the Proxy's ticks to the node's end"
  let proxy_persisting =
    spell_plan.Spell(
      ..proxy_spell(schedule: every_two_seconds()),
      caster_persistence: Some(
        prerequisites.single(id: 903, condition: #(28, 1, 0, 0)),
      ),
    )
  let proxy_in_combat =
    pressed(
      plans: support.plans_of([proxy_persisting]),
      caster: in_combat,
      struck: [],
      answer: held,
    )
    |> fn(run) {
      ran(caster: in_combat, run:, until_ms: 3000, struck: [], answer: held)
    }
  let proxy_ended =
    stepped(
      run: proxy_in_combat,
      at: 3500,
      taken: cast.persisted(
        cast: proxy_in_combat.state,
        caster: support.caster_in_combat(in_combat: False),
        now: support.at(ms: 3500),
        place_of: fn(_) { Error(Nil) },
      ),
    )
  assert proxy_ended.pending == []
    as "the persistence's end cancels every tick timer of the Proxy, so no child follows"
  // An open row: a 0x801 after the first go keeps its ticks for as long as the node lasts,
  // and a persistence's end cancels them.
  let open_twice =
    spell_plan.Spell(
      ..proxy_spell(schedule: support.open_schedule(delay_ms: 0, tick_ms: 2000)),
      phase_delays_ms: [0, 1000],
    )
  let open_first =
    pressed(
      plans: support.plans_of([open_twice]),
      caster: support.caster(),
      struck: [],
      answer: held,
    )
  let assert [#(_, open_press)] = open_first.steps
  let assert Ok(open_taken) =
    support.cancelled_in(
      plans: support.plans_of([open_twice]),
      state: open_first.state,
      cast_id: support.pressed_id(effects: open_press),
      reason: cast_result.from_value(11),
      bit: 1,
      at: 1500,
    )
  let open_kept =
    stepped(run: open_first, at: 1500, taken: open_taken)
    |> fn(run) {
      ran(
        caster: support.caster(),
        run:,
        until_ms: 11_000,
        struck: [],
        answer: held,
      )
    }
  assert child_times(run: open_kept) == [3000, 5000, 7000, 9000, 11_000]
    as "a 0x801 after the first go keeps the open row ticking: no node's end bounds it"
  assert support.tick_timers(state: open_kept.state) == 1
    as "one timer, re-armed one tick at a time"
  let open_persisting =
    spell_plan.Spell(
      ..proxy_spell(schedule: support.open_schedule(delay_ms: 0, tick_ms: 2000)),
      caster_persistence: Some(
        prerequisites.single(id: 903, condition: #(28, 1, 0, 0)),
      ),
    )
  let open_in_combat =
    pressed(
      plans: support.plans_of([open_persisting]),
      caster: in_combat,
      struck: [],
      answer: held,
    )
    |> fn(run) {
      ran(caster: in_combat, run:, until_ms: 3000, struck: [], answer: held)
    }
  assert support.tick_timers(state: open_in_combat.state) == 1
    as "the open row's next tick is armed while the persistence holds"
  let open_ended =
    stepped(
      run: open_in_combat,
      at: 3500,
      taken: cast.persisted(
        cast: open_in_combat.state,
        caster: support.caster_in_combat(in_combat: False),
        now: support.at(ms: 3500),
        place_of: fn(_) { Error(Nil) },
      ),
    )
  assert open_ended.pending == []
    && support.tick_timers(state: open_ended.state) == 0
    as "the persistence's end cancels the open row's tick, so no child follows"
}

// ---- heal rows ----

/// A heal row of Mind Over Body's formula (Spell4Effects 62019: 0.3281 of Support Power
/// and 17.51 a level), planted as periodic on the caster with this schedule.
fn health_heal(schedule schedule: ticking.Schedule) -> spell_plan.Heal {
  health_heal_of(effect_id: 62_019, schedule:)
}

/// Mind Over Body's heal row under the id `effect_id`.
fn health_heal_of(
  effect_id effect_id: Int,
  schedule schedule: ticking.Schedule,
) -> spell_plan.Heal {
  spell_plan.TickingHeal(
    effect_id: Spell4EffectsId(effect_id),
    vital: effect_kind.Health,
    phase_flags: -1,
    aim: AimsAtCaster,
    condition: spell_plan.Always,
    tag: spend.always,
    formula: Formula(multiplier: 1.0, base: 0.0, parameters: [
      Parameter(kind: 13, value: 0.3281),
      Parameter(kind: 10, value: 17.51),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
    ]),
    schedule:,
  )
}

/// Row 210834: 0.125 of the maximum shield each tick.
fn shield_heal(schedule schedule: ticking.Schedule) -> spell_plan.Heal {
  spell_plan.TickingHeal(
    effect_id: Spell4EffectsId(210_834),
    vital: effect_kind.Shield,
    phase_flags: -1,
    aim: AimsAtCaster,
    condition: spell_plan.Always,
    tag: spend.always,
    formula: Formula(multiplier: 1.0, base: 0.0, parameters: [
      Parameter(kind: 16, value: 0.125),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
    ]),
    schedule:,
  )
}

/// The caster of level 5 and 400 Support Rating, with 500 of its 736 health and 250 of
/// its 450 shield: Mind Over Body's formula reads it as round(0.3281 x 100) + 17.51 x 5 =
/// 33 + 87.55 = 120.55, which is 121 (the stat part is rounded alone, `0x140565600`).
fn healing_caster() -> Caster {
  support.healing_caster(health: 500)
}

/// A cast of base 3 with these heal rows to its end, its go striking nothing.
fn heal_run(rows rows: List(spell_plan.Heal)) -> Run {
  let spell =
    support.with_effects(
      spell: surge(),
      kinds: list.map(rows, spell_plan.HealEffect),
    )
  pressed(
    plans: support.plans_of([spell]),
    caster: healing_caster(),
    struck: [],
    answer: held,
  )
  |> fn(run) {
    ran(
      caster: healing_caster(),
      run:,
      until_ms: 20_000,
      struck: [],
      answer: held,
    )
  }
}

fn surge_run_until(until_ms until_ms: Int) -> Run {
  surge_ran(
    spell: surge(),
    ticking: surge_ticking(),
    answer: landed(killed: 0),
    until_ms:,
  )
}

/// The heals the effects start, as the row, the vital and the amount.
fn heals(
  effects effects: List(Effect),
) -> List(#(Int, effect_kind.Vital, Int)) {
  list.filter_map(support.caster_change_starts(effects:), fn(start) {
    case start.1 {
      cast_state.Heal(vital:, amount:, ..) ->
        Ok(#({ start.0 }.effect_id.value, vital, amount))
      cast_state.HeldChange(player_change.Property(..))
      | cast_state.Look(..)
      | cast_state.HeldChange(player_change.Absorb(..)) -> Error(Nil)
    }
  })
}

fn first_written_before_heal(effects effects: List(Effect)) -> Bool {
  let #(before, from_heal) =
    list.split_while(effects, fn(effect) {
      support.caster_change_starts(effects: [effect]) == []
    })
  let ticks_in = fn(effects) {
    support.frames_of(message_id: spell_effect_tick.message_id, effects:)
  }
  list.length(ticks_in(before)) == 1
  && list.length(support.caster_change_starts(effects: from_heal)) == 1
  && ticks_in(from_heal) == []
}

fn heal_description(
  amount amount: Int,
  kind kind: damage_type.DamageType,
) -> SpellDamageDescription {
  heal_description_as(amount:, kind:, combat_result: combat_result.Hit)
}

fn critical_heal_description(
  amount amount: Int,
  kind kind: damage_type.DamageType,
) -> SpellDamageDescription {
  heal_description_as(amount:, kind:, combat_result: combat_result.Critical)
}

fn heal_description_as(
  amount amount: Int,
  kind kind: damage_type.DamageType,
  combat_result combat_result: combat_result.CombatResult,
) -> SpellDamageDescription {
  support.landed_damage(amount:, killed: 0, combat_result:, damage_type: kind)
}

/// The caster with a crit chance of 0.25 and a severity of 1.5.
fn critical_caster() -> Caster {
  cast_state.Caster(
    ..healing_caster(),
    critical: rating.Critical(chance: 0.25, severity: 1.5),
    multi_hit: rating.MultiHit(chance: 0.0, size: 0.0),
  )
}

/// The pending timers of a cast of these heal rows that press at `press_ms`, earliest
/// first, with the state after its go.
fn heal_pressed(
  rows rows: List(spell_plan.Heal),
  struck struck: List(cast_state.Struck),
) -> Run {
  pressed(
    plans: support.plans_of([
      support.with_effects(
        spell: surge(),
        kinds: list.map(rows, spell_plan.HealEffect),
      ),
    ]),
    caster: critical_caster(),
    struck:,
    answer: held,
  )
}

/// Each heal the effects start: the row, the amount and whether it is critical.
fn heals_critical(effects effects: List(Effect)) -> List(#(Int, Int, Bool)) {
  list.filter_map(support.caster_change_starts(effects:), fn(start) {
    case start.1 {
      cast_state.Heal(amount:, critical:, ..) ->
        Ok(#({ start.0 }.effect_id.value, amount, critical))
      _ -> Error(Nil)
    }
  })
}

// ---- periodic Proxy rows ----

/// Row 121345's child: Spell4 71371, which each tick of a Proxy row below casts.
fn proxy_child() -> Spell {
  support.child(spell4_id: 71_371, base: 71_371)
}

/// A Proxy row aimed at the caster in every phase, with no gate, that casts `proxy_child` at
/// each tick of `schedule`, under the row id `effect_id`.
fn proxy_row_of(
  effect_id effect_id: Int,
  schedule schedule: ticking.Schedule,
) -> spell_plan.Proxy {
  spell_plan.Proxy(
    effect_id: Spell4EffectsId(effect_id),
    delay_ms: 0,
    phase_flags: -1,
    condition: spell_plan.Always,
    tag: spend.always,
    target: spell_plan.OnCaster,
    spell: proxy_child(),
    ability: None,
    gains: [],
    period: Some(spell_plan.Periodic(schedule:, persistence: None, at_go: [])),
  )
}

/// The planted base 3 spell with a periodic Proxy row of this schedule.
fn proxy_spell(schedule schedule: ticking.Schedule) -> Spell {
  support.with_effects(spell: surge(), kinds: [
    spell_plan.ProxyEffect(proxy_row_of(effect_id: 121_345, schedule:)),
  ])
}

/// The Proxy row of `proxy_row_of` aimed at the area. A cast of it ticks on the cast's
/// primary target, the caster in these scenes, and each tick asks for the units inside the
/// area (`FindProxyTickUnits`); the scenes leave the asks unanswered.
fn area_proxy_row_of(
  effect_id effect_id: Int,
  schedule schedule: ticking.Schedule,
) -> spell_plan.Proxy {
  spell_plan.Proxy(
    ..proxy_row_of(effect_id:, schedule:),
    target: spell_plan.OnEachStruck,
  )
}

/// The planted base 3 spell with a periodic Proxy row aimed at the area of this schedule.
fn area_proxy_spell(schedule schedule: ticking.Schedule) -> Spell {
  support.with_effects(spell: surge(), kinds: [
    spell_plan.ProxyEffect(area_proxy_row_of(effect_id: 121_345, schedule:)),
  ])
}

/// The Proxy ticks of the run that asked for units, in order.
fn proxy_asks(run run: Run) -> List(cast_state.ProxyTickAsked) {
  list.flat_map(run.steps, fn(step) { support.proxy_tick_asks(effects: step.1) })
}

/// The ticks the effects land, in order: a damage tick as `strike unit row`, an area
/// Proxy's ask as `find unit row` and a heal tick's 0x7f8 as `heal tick`.
fn tick_marks(effects effects: List(Effect)) -> List(String) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.TickStrike(asked:) ->
        Ok(
          "strike "
          <> int.to_string(asked.unit_id)
          <> " "
          <> int.to_string(asked.effect_id.value),
        )
      cast_state.FindProxyTickUnits(asked:) ->
        Ok(
          "find "
          <> int.to_string(asked.primary_target)
          <> " "
          <> int.to_string(asked.effect_id.value),
        )
      cast_state.Send(frame:) ->
        case frame.message_id == spell_effect_tick.message_id {
          True -> Ok("heal tick")
          False -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// Row 82888's schedule (delay 1000, tickTime 1000, durationTime 4000), as a Proxy row's.
fn atomic_proxy() -> ticking.Schedule {
  Schedule(delay_ms: 1000, tick_ms: 1000, duration_ms: 4000, count: Ticks(4))
}

/// A cast of the spell, its go striking nothing, run to `until_ms`.
fn proxy_run(spell spell: Spell, until_ms until_ms: Int) -> Run {
  pressed(
    plans: support.plans_of([spell]),
    caster: support.caster(),
    struck: [],
    answer: held,
  )
  |> fn(run) {
    ran(caster: support.caster(), run:, until_ms:, struck: [], answer: held)
  }
}

fn first_step(run run: Run) -> #(Int, List(Effect)) {
  let assert [first, ..] = run.steps as "a run has its press step"
  first
}

/// The Spell4 id of each 0x7ff the effects write.
fn children_started(effects effects: List(Effect)) -> List(Int) {
  list.map(support.started_in(effects:), fn(start) { start.spell4_id })
}

/// The time of the step of each 0x7ff the run writes.
fn child_times(run run: Run) -> List(Int) {
  list.flat_map(run.steps, fn(step) {
    list.map(children_started(effects: step.1), fn(_) { step.0 })
  })
}

fn lasting_stack_of_one() -> lasting.Stack {
  lasting.Stack(group_id: 1, cap: 1, kind: lasting.PerCaster, priority: 100)
}

fn cast_result_failed_id() -> Int {
  spell_failed.message_id
}

pub fn leaving_the_world_drops_an_open_proxys_ticks_and_its_cast_test() -> Nil {
  use <- owned_test.run(5000)
  let run =
    proxy_run(
      spell: proxy_spell(schedule: support.open_schedule(
        delay_ms: 1000,
        tick_ms: 1000,
      )),
      until_ms: 3000,
    )
  assert dict.size(run.state.lingering) == 1 && dict.size(run.state.casts) == 0
    as "the go has gone: the cast lingers on its node, which lasts until removed"
  let timers = dict.keys(run.state.timers)
  assert list.length(timers) == 1
    as "the open row's next tick is armed, and nothing else"
  let #(state, effects) = cast_tick.left(cast: run.state)
  assert dict.size(state.casts) == 0
    && dict.size(state.lingering) == 0
    && dict.size(state.timers) == 0
    as "the cast, its lingering cast and every timer are gone"
  assert support.cancelled_timers(effects:) == timers
    as "the armed tick's timer is cancelled"
  assert support.writes(effects:) == []
    as "leaving writes nothing: the client ends its own casts"
}
