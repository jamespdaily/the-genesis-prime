//// The multi-heal of the caster's own heals (`genesis_prime/unit/cast/cast`), and the
//// event a multi-heal raises (`genesis_prime/unit/cast/proc`). Expected values come from
//// these places.
//// - The heal is Mind Over Body's row (Spell4Effects 62019): 121 for the caster of level 5
////   and 400 Support Rating (`cast_support.healing_caster`). Energize's row 228914 is 0.3 of
////   the missing shield, 60 for 250 of 450.
//// - A multi-heal of size 0.3 adds round(0.3 x 121) = 36, or round(0.3 x 60) = 18, a share
////   of the amount before any critical: a server's choice, as a multi-hit's.
//// - The client shows the extra heal from the first entry of the description's `hits`: its
////   amount as nHealAmount and its overheal as nOverheal, a kind of 2 as a plain hit
////   (`opcode.0x7f4.hit_entry`).
//// - The character sheet says a multi-heal is on "each application of damage or healing"
////   (LocalizedText 711608), so a shield heal and a heal tick may multi-heal.
//// - The spells that wait for one say "direct" (LocalizedText 488143 and 497604), so only a
////   go's health heal raises the event: a guess for a tick and for a shield heal.

import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription, SpellDamageDescription,
}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_effect_tick
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_hit_entry.{
  type SpellHitEntry, SpellHitEntry,
}
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/combat/damage.{Formula, Parameter}
import genesis_prime/shared/combat/heal_parts.{Split}
import genesis_prime/shared/combat/hit.{HealDraw}
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/combat/rating
import genesis_prime/shared/combat/strike_tell.{HealLanded}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_plan.{
  AimsAtCaster, AimsAtPrimaryTarget, Always,
}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/ticking.{Schedule, Ticks}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{type Caster, type Effect} as cast_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import tools/owned_test
import unit/cast/cast_support as support

/// The planted base 3 is bag index 11 (`cast_support.abilities`).
const bag_of_base_3 = 11

const chance = 0.5

const size = 0.3

/// A multi roll below the chance, with no critical roll.
const multi = HealDraw(critical: None, multi: Some(0.3))

/// The caster of 736 health at `health`, whose heals are critical at 1.5 below 0.25 and
/// multi-heal by `size` below `chance`.
fn healer(health health: Int, size size: Float) -> Caster {
  cast_state.Caster(
    ..support.healing_caster(health:),
    critical: rating.Critical(chance: 0.25, severity: 1.5),
    multi_hit: rating.MultiHit(chance:, size:),
  )
}

/// Mind Over Body's heal row on the caster.
fn health_heal() -> spell_plan.Heal {
  support.heal_row(
    id: 62_019,
    vital: effect_kind.Health,
    aim: AimsAtPrimaryTarget,
    delay_ms: 0,
    condition: Always,
    formula: support.mind_over_body_formula(),
  )
}

/// Energize's heal row on the caster: 0.3 of the missing shield.
fn shield_heal() -> spell_plan.Heal {
  support.heal_row(
    id: 228_914,
    vital: effect_kind.Shield,
    aim: AimsAtCaster,
    delay_ms: 0,
    condition: Always,
    formula: Formula(multiplier: 1.0, base: 0.0, parameters: [
      Parameter(kind: 22, value: 0.3),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
    ]),
  )
}

/// Mind Over Body's heal once, a second after the press.
fn ticking_heal() -> spell_plan.Heal {
  spell_plan.TickingHeal(
    effect_id: Spell4EffectsId(62_019),
    vital: effect_kind.Health,
    phase_flags: -1,
    aim: AimsAtCaster,
    condition: Always,
    tag: spend.always,
    formula: support.mind_over_body_formula(),
    schedule: Schedule(
      delay_ms: 0,
      tick_ms: 1000,
      duration_ms: 1000,
      count: Ticks(1),
    ),
  )
}

fn plans_of(row row: spell_plan.Heal) {
  support.plans_of([
    support.with_effects(
      spell: support.child(spell4_id: 69_450, base: 3),
      kinds: [spell_plan.HealEffect(row)],
    ),
  ])
}

/// The state before and after the go of a press of `row` that takes `draw`, and the go's
/// effects.
fn went(
  caster caster: Caster,
  row row: spell_plan.Heal,
  draw draw: hit.HealDraw,
) -> #(cast_state.State, cast_state.State, List(Effect)) {
  let #(state, effects) =
    support.pressed_raw_in(
      plans: plans_of(row:),
      state: cast_state.new(),
      caster:,
      bag_index: bag_of_base_3,
      target: 0,
      at: 1000,
    )
  let assert [asked] =
    list.filter_map(effects, fn(effect) {
      case effect {
        cast_state.Strike(asked:) -> Ok(asked)
        _ -> Error(Nil)
      }
    })
    as "the press asks its one go"
  let #(after, went) =
    cast.went(
      cast: state,
      caster:,
      now: support.at(ms: 1000),
      cast_id: asked.cast_id,
      phase: asked.phase,
      spell: Error(Nil),
      struck: [],
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.new(),
      rolls: [],
      heal_rolls: [draw],
      gates_passed: dict.new(),
      node_left_out: dict.new(),
      stack_lodged: [],
      in_area: [],
      fired: False,
    )
  #(state, after, went)
}

/// The descriptions of the heals the go's 0x7f4 lists.
fn listed(effects effects: List(Effect)) -> List(SpellDamageDescription) {
  let assert [go] = support.frames_of(message_id: spell_go.message_id, effects:)
  let assert Ok(go) = spell_go.decode(go.body)
  use target <- list.flat_map(go.targets)
  use info <- list.filter_map(target.effects)
  case info.result {
    spell_effect_result.Damage(damage) -> Ok(damage.description)
    _ -> Error(Nil)
  }
}

/// The heals the effects start on the caster: the amount and the multi-heal's.
fn started(
  effects effects: List(Effect),
) -> List(#(Int, option.Option(cast_state.MultiHeal))) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.CasterChangeStarts(
        change: cast_state.Heal(amount:, multi:, ..),
        ..,
      ) -> Ok(#(amount, multi))
      _ -> Error(Nil)
    }
  })
}

fn heal(
  amount amount: Int,
  overheal overheal: Int,
  kind kind: damage_type.DamageType,
  result result: combat_result.CombatResult,
  hits hits: List(SpellHitEntry),
) -> SpellDamageDescription {
  SpellDamageDescription(
    ..support.landed_damage(
      amount:,
      killed: 0,
      combat_result: result,
      damage_type: kind,
    ),
    overkill: overheal,
    hits:,
  )
}

fn entry(amount amount: Int, overheal overheal: Int) -> SpellHitEntry {
  SpellHitEntry(
    raw_damage: amount,
    amount:,
    overheal:,
    absorption: 0,
    shield: 0,
    glance: 0,
    overkill: 0,
    kind: 2,
  )
}

fn direct(amount amount: Int) -> option.Option(cast_state.MultiHeal) {
  Some(cast_state.MultiHeal(amount:, application: cast_state.Direct))
}

pub fn a_multi_heal_adds_one_extra_heal_within_the_missing_health_test() -> Nil {
  use <- owned_test.run(10_000)
  let plain = fn(overheal, hits) {
    heal(
      amount: 121,
      overheal:,
      kind: damage_type.Heal,
      result: combat_result.Hit,
      hits:,
    )
  }
  let rows = [
    #(
      "236 missing takes both heals whole",
      500,
      size,
      multi,
      plain(0, [entry(36, 0)]),
      #(121, direct(36)),
    ),
    #(
      "136 missing leaves the extra heal 15 of room, so 21 of it is overheal",
      600,
      size,
      multi,
      plain(0, [entry(36, 21)]),
      #(121, direct(36)),
    ),
    #(
      "at full health each heal is all overheal",
      736,
      size,
      multi,
      plain(121, [entry(36, 36)]),
      #(121, direct(36)),
    ),
    #(
      "a roll at the chance adds none",
      500,
      size,
      HealDraw(critical: None, multi: Some(chance)),
      plain(0, []),
      #(121, None),
    ),
    #(
      "an extra heal of 0.48 rounds to nothing and is none",
      500,
      0.004,
      multi,
      plain(0, []),
      #(121, None),
    ),
    #(
      "a critical heal's extra is of the amount before the critical, a plain hit",
      500,
      size,
      HealDraw(critical: Some(0.0), multi: Some(0.3)),
      heal(
        amount: 182,
        overheal: 0,
        kind: damage_type.Heal,
        result: combat_result.Critical,
        hits: [entry(36, 0)],
      ),
      #(182, direct(36)),
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, health, size, draw, described, change) = row
    let #(_, _, effects) =
      went(caster: healer(health:, size:), row: health_heal(), draw:)
    assert listed(effects:) == [described] as why
    assert started(effects:) == [change] as why
  })
}

pub fn a_shield_heal_and_a_heal_tick_may_multi_heal_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = healer(health: 500, size:)
  let #(_, _, effects) = went(caster:, row: shield_heal(), draw: multi)
  assert listed(effects:)
    == [
      heal(
        amount: 60,
        overheal: 0,
        kind: damage_type.HealShields,
        result: combat_result.Hit,
        hits: [entry(18, 0)],
      ),
    ]
    as "the shield heal carries its extra heal"
  assert started(effects:) == [#(60, direct(18))]
  let #(_, state, effects) = went(caster:, row: ticking_heal(), draw: multi)
  let assert [#(timer, after_ms), ..] = support.started_timers(effects:)
    as "the tick has its timer"
  let #(_, ticked) =
    cast.timer_fired(
      cast: state,
      timer:,
      caster:,
      now: support.at(ms: 1000 + after_ms),
      heal_rolls: [multi],
    )
  assert list.flat_map(
      support.frames_of(
        message_id: spell_effect_tick.message_id,
        effects: ticked,
      ),
      fn(frame) {
        let assert Ok(tick) = spell_effect_tick.decode(frame.body)
        tick.descriptions
      },
    )
    == [
      heal(
        amount: 121,
        overheal: 0,
        kind: damage_type.Heal,
        result: combat_result.Hit,
        hits: [entry(36, 0)],
      ),
    ]
    as "the heal tick carries its extra heal"
  assert started(effects: ticked)
    == [
      #(
        121,
        Some(cast_state.MultiHeal(amount: 36, application: cast_state.Periodic)),
      ),
    ]
}

/// The units the multi-heal events among these name.
fn multi_healed(
  events events: List(proc_event.Event),
) -> List(option.Option(Int)) {
  list.filter_map(events, fn(event) {
    case event.trigger == spell_plan.LandsMultiHeal {
      True -> Ok(event.other_unit)
      False -> Error(Nil)
    }
  })
}

pub fn only_a_direct_health_multi_heal_raises_the_multi_heal_event_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = healer(health: 500, size:)
  let own = fn(row, draw) {
    let #(before, after, effects) = went(caster:, row:, draw:)
    multi_healed(cast_proc.heals_landed(before:, after:, effects:))
  }
  assert own(health_heal(), multi) == [None] as "the go's health multi-heal"
  assert own(health_heal(), hit.no_heal_draw) == [] as "a single heal"
  assert own(shield_heal(), multi) == [] as "a shield heal's multi-heal"
  let #(_, state, effects) = went(caster:, row: ticking_heal(), draw: multi)
  let assert [#(timer, after_ms), ..] = support.started_timers(effects:)
    as "the tick has its timer"
  let #(after, ticked) =
    cast.timer_fired(
      cast: state,
      timer:,
      caster:,
      now: support.at(ms: 1000 + after_ms),
      heal_rolls: [multi],
    )
  assert multi_healed(cast_proc.heals_landed(
      before: state,
      after:,
      effects: ticked,
    ))
    == []
    as "a tick's multi-heal"
  // Another player's heal: the events of the go's round, from the player's answer.
  let ally = fn(vital, extra, application) {
    let heals = [
      HealLanded(
        effect_id: Spell4EffectsId(62_019),
        vital:,
        split: Split(amount: 121, shield: 0, health: 121, overheal: 0),
        critical: False,
        extra:,
      ),
    ]
    multi_healed(cast_proc.hit_events(
      spell: support.child(spell4_id: 69_450, base: 3),
      struck: [
        support.hit_with(
          unit_id: 9,
          unit: cast_state.HitOtherPlayer(heals:),
          descriptions: [],
          controls: [],
          ticking: [],
        ),
      ],
      application:,
    ))
  }
  let extra = Some(Split(amount: 36, shield: 0, health: 36, overheal: 0))
  assert ally(effect_kind.Health, extra, cast_state.Direct) == [Some(9)]
    as "an ally's multi-heal of the go"
  assert ally(effect_kind.Health, None, cast_state.Direct) == []
    as "an ally's single heal"
  assert ally(effect_kind.Shield, extra, cast_state.Direct) == []
    as "an ally's shield multi-heal"
  assert ally(effect_kind.Health, extra, cast_state.Periodic) == []
    as "an ally's tick"
}
