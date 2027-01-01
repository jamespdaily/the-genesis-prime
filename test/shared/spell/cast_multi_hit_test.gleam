//// The multi-hit of the caster's strikes as its procs see it (`genesis_prime/unit/cast/cast`),
//// run as the pure rule. Expected values come from these places.
//// - The Medic's start passive (Spell4 52081) holds Proc row Spell4Effects 130893: kind 251,
////   casts Spell4 54913, the hit's spell in group 333, behind Prerequisite 23997, which asks
////   for Atomize (Spell4Base 25692) or its other form on the action bar.
//// - Only a direct strike lands a multi-hit a Proc row sees: the spells that wait for one
////   say "direct Multi-Hit" (LocalizedText 488143, 497604). That a tick's extra hit raises
////   none is the server's guess.

import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_damage_description.{
  SpellDamageDescription,
}
import genesis_prime/data/message/spell_hit_entry.{SpellHitEntry}
import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId, Spell4Id}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/lasting.{LastingRow}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{
  type Plans, type Spell, AliveOrDead, Always, AnySpell, AtHolder, ConditionBits,
  KeepsStealth, ProcRow, Spell,
}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/ticking
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import gleam/dict
import gleam/list
import gleam/option.{Some}
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

/// The Spell4 of the planted ability of base 2, which the caster's bag holds at 10.
const hitter_spell4 = 250_001

const bag_of_base_2 = 10

fn hitter(groups groups: List(Int)) -> Spell {
  Spell(..support.child(spell4_id: hitter_spell4, base: 2), school: 2, groups:)
}

/// A landed blow of 10, with an extra hit of 3 when `extra`.
fn blow(extra extra: Bool) -> hit.Description {
  let main =
    support.landed_damage(
      amount: 10,
      killed: 0,
      combat_result: combat_result.Hit,
      damage_type: damage_type.Tech,
    )
  let hits = case extra {
    True -> [
      SpellHitEntry(
        raw_damage: 3,
        amount: 3,
        overheal: 0,
        absorption: 0,
        shield: 0,
        glance: 0,
        overkill: 0,
        kind: 2,
      ),
    ]
    False -> []
  }
  hit.Description(
    spell4_effects_id: 96_125,
    delay_ms: 0,
    damage: SpellDamageDescription(..main, hits:),
  )
}

/// A hit on creature 31 with these blows and periodic rows.
fn struck_creature(
  descriptions descriptions: List(hit.Description),
  ticking ticking: List(spell_area.TickingDamage),
) -> cast_state.Struck {
  support.hit_with(
    unit_id: 31,
    unit: support.first_life,
    descriptions:,
    controls: [],
    ticking:,
  )
}

/// A press of the hitter at 1000 whose go strikes `struck`, every other go striking none.
fn pressed(
  plans plans: Plans,
  state state: State,
  caster caster: Caster,
  struck struck: cast_state.Struck,
) -> #(State, List(Effect)) {
  let #(state, effects) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: 1000,
    )
  support.answered_each(
    caster:,
    state:,
    effects:,
    at: 1000,
    struck_of: fn(asked) {
      case asked.spell4_id == Spell4Id(hitter_spell4) {
        True -> [struck]
        False -> []
      }
    },
    rolls: [],
    poses: dict.new(),
  )
}

fn starts_of(spell4_id spell4_id: Int, effects effects: List(Effect)) -> Int {
  list.count(support.started_in(effects:), fn(start) {
    start.spell4_id == spell4_id
  })
}

/// The state once `passive`, the spell of this base, stands.
fn standing(
  plans plans: Plans,
  base base: Int,
  caster caster: Caster,
) -> State {
  let #(state, effects) =
    support.standing_started(
      cast: cast_state.new(),
      caster:,
      plans:,
      base: Spell4BaseId(base),
      now: support.at(ms: 500),
    )
  support.answered_as(caster:, state:, effects:, at: 500, struck: [], rolls: []).0
}

/// A spell a proc casts: no cast time, no cooldown and a caster of any life.
fn cast_of_proc(spell4_id spell4_id: Int) -> Spell {
  Spell(
    ..support.child(spell4_id:, base: spell4_id),
    caster_death: AliveOrDead,
    caster_bits: ConditionBits(mask: 0, value: 0),
    target_death: AliveOrDead,
    stealth_change: KeepsStealth,
  )
}

/// A Proc row that casts `casts` at the holder on each event of `trigger`.
fn row(
  id id: Int,
  trigger trigger: spell_plan.Trigger,
  casts casts: Int,
) -> spell_plan.ProcRow {
  ProcRow(
    effect_id: Spell4EffectsId(id),
    phase_flags: -1,
    holder: spell_plan.HeldByCaster,
    trigger:,
    spell: cast_of_proc(spell4_id: casts),
    chance: 1.0,
    limit: spell_plan.ForLife(count: 1000),
    filter: AnySpell,
    aim: AtHolder,
    event_gate: option.None,
    holder_gate: option.None,
    delay_ms: 0,
    row: LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
    condition: Always,
    tag: spend.always,
  )
}

/// A periodic Magic damage row of three ticks, 2 s apart.
fn periodic() -> List(spell_area.TickingDamage) {
  [
    spell_area.TickingDamage(
      damage: spell_area.DamageEffect(
        effect_id: Spell4EffectsId(96_125),
        damage_type: 3,
        delay_ms: 0,
        phase_flags: -1,
        aim: spell_plan.AimsAtArea,
        formula: damage.Formula(multiplier: 1.0, base: 0.0, parameters: [
          damage.Parameter(kind: 10, value: 8.14),
        ]),
        threat_multiplier: 1.0,
        condition: Always,
        tag: spend.always,
      ),
      schedule: ticking.Schedule(
        delay_ms: 0,
        tick_ms: 2000,
        duration_ms: 6000,
        count: ticking.Ticks(3),
      ),
    ),
  ]
}

/// The effects of the first periodic tick after the press: the tick's strike asked, it
/// landed with `description`, and the procs it raises matched.
fn first_tick(
  state state: State,
  effects effects: List(Effect),
  caster caster: Caster,
  description description: hit.Description,
) -> List(Effect) {
  let assert Ok(#(state, asked, at)) =
    list.find_map(support.started_timers(effects:), fn(started) {
      let #(timer, after_ms) = started
      let at = 1000 + after_ms
      let #(state, fired) = support.fired_raw_as(caster:, state:, timer:, at:)
      case support.tick_strikes(effects: fired) {
        [asked, ..] -> Ok(#(state, asked, at))
        [] -> Error(Nil)
      }
    })
    as "one of the press's timers asks the first tick"
  cast.ticked(
    cast: state,
    caster:,
    now: support.at(ms: at),
    asked:,
    struck: Some(struck_creature(descriptions: [description], ticking: [])),
  )
  |> support.then_procs(caster:, at:)
  |> fn(step) { step.1 }
}

pub fn a_ticks_multi_hit_starts_no_spell_that_waits_for_a_direct_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let waits_for_multi = 250_201
  let waits_for_hit = 250_202
  let holder =
    support.with_effects(
      spell: Spell(
        ..support.child(spell4_id: 250_101, base: 250_101),
        stealth_change: KeepsStealth,
      ),
      kinds: [
        spell_plan.ProcEffect(row(
          id: 1,
          trigger: spell_plan.LandsMultiHit,
          casts: waits_for_multi,
        )),
        spell_plan.ProcEffect(row(
          id: 2,
          trigger: spell_plan.LandsHit,
          casts: waits_for_hit,
        )),
      ],
    )
  let plans = support.plans_of([holder, hitter(groups: [])])
  let caster = support.caster()
  let state = standing(plans:, base: 250_101, caster:)
  let #(state, effects) =
    pressed(
      plans:,
      state:,
      caster:,
      struck: struck_creature(
        descriptions: [blow(extra: True)],
        ticking: periodic(),
      ),
    )
  assert starts_of(spell4_id: waits_for_multi, effects:) == 1
    as "the go's multi-hit is a direct one"
  let ticked =
    first_tick(state:, effects:, caster:, description: blow(extra: True))
  assert starts_of(spell4_id: waits_for_hit, effects: ticked) == 1
    as "the tick lands a hit"
  assert starts_of(spell4_id: waits_for_multi, effects: ticked) == 0
    as "and its multi-hit is not direct"
}

pub fn a_multi_hit_starts_the_spell_that_waits_for_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let atomize_fluff = 54_913
  let atomize = Spell4BaseId(25_692)
  let fissure = Spell4BaseId(26_038)
  list.each(
    [
      #(atomize, [333], True, 1, "a multi-hit of group 333, Atomize on the bar"),
      #(atomize, [333], False, 0, "a hit with no multi-hit"),
      #(fissure, [333], True, 0, "Atomize off the action bar"),
      #(atomize, [], True, 0, "a multi-hit of a spell outside group 333"),
    ],
    fn(case_) {
      let #(on_bar, groups, extra, starts, why) = case_
      let medic = support.caster()
      let caster =
        cast_state.Caster(
          ..medic,
          player: prerequisite.Player(..medic.player, class_id: 4),
          checker: prerequisite.Checker(
            ..medic.checker,
            bar: Some([
              Some(on_bar),
            ]),
          ),
        )
      let plans =
        support.with_spells(
          plans: spell_plan.pressable_plans(tables: fixture_tables.shared()),
          spells: [hitter(groups:)],
        )
      // The Medic's start passive, Spell4 52081 of Spell4Base 34305.
      let state = standing(plans:, base: 34_305, caster:)
      let #(_, effects) =
        pressed(
          plans:,
          state:,
          caster:,
          struck: struck_creature(descriptions: [blow(extra:)], ticking: []),
        )
      assert starts_of(spell4_id: atomize_fluff, effects:) == starts as why
    },
  )
}
