//// Casts whose rows name a second go on a Normal cast, and the FacilityModification rows,
//// through the cast and strike rules. Expected values come from these places, each named at
//// its assertion:
//// - The client's rows: Ricochet (base 25626, castMethod 0) tier 1 41429 and tier 9 54836,
////   each a damage row and a Proxy to its bounce (41811, 54848), phaseFlags 2; Bum Rush
////   59080, whose Proxy 181050 starts 58502 (rows 181020, 181022 and 181023, damage taken
////   of each type for 3000 ms, phaseFlags 2); Geist 36155 and 55895 (rows 178041 and 133408,
////   effect type 71); 35741 (row 72569: 20 of vital 6 behind prerequisite 903).
//// - A Normal cast has one go, so a mask that names only a later go applies there
////   (`Spell4Effects.phaseFlags.normal`).
//// - Type 71 does nothing in the client but keep its time on the unit
////   (`Spell4Effects.effectType.71`).
//// - The server's choice: one 20 Volatility for each Ricochet cast, not one for each bounce.

import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id, UnitProperty2Id}
import genesis_prime/shared/spell/class_resource.{Gain}
import genesis_prime/shared/spell/server_proxy.{Row}
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/state.{type Caster, type Effect} as cast_state
import genesis_prime/unit/spell/strike
import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import support/already_there
import support/cast_struck_support
import support/channel_support
import support/fixture_tables
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/strike_support

const near = 10

const far = 11

const third = 12

/// One go the rule asked for: the spell, its primary target and the units a damage blow of
/// the go was told to.
type Go {
  Go(spell4_id: Int, primary: Int, damaged: List(Int))
}

/// The goes of an Engineer's press of this spell, the near foe 2 m ahead and the far one
/// 4 m ahead, each go striking what the strike rule selects.
fn goes_of(spell4_id spell4_id: Int) -> List(Go) {
  let scene =
    channel_support.channel_scene(
      spell: spell_tables.client_spell(spell4_id:),
      class_id: 2,
      holding: 0.0,
    )
  let areas = spell_area.areas(tables: fixture_tables.shared())
  let asked_goes = process.new_subject()
  let foes =
    dict.from_list([
      #(near, strike_support.foe_at(x: 0.0, z: -2.0)),
      #(far, strike_support.foe_at(x: 0.0, z: -4.0)),
    ])
  let struck = fn(at_ms, asked: cast_state.GoAsked) {
    let selection =
      strike.select(
        asked:,
        attacker: strike_support.attacker(),
        picture: foes,
        areas:,
        now_ms: at_ms,
      )
    process.send(
      asked_goes,
      Go(
        spell4_id: asked.spell4_id.value,
        primary: asked.primary_target,
        damaged: cast_struck_support.damaged(selection:),
      ),
    )
    support.hits(list.map(selection.units, fn(aimed) { aimed.unit_id }))
  }
  let #(state, raw, _) = channel_support.pressed(scene:)
  let #(state, pressed) =
    channel_support.answered(scene:, state:, effects: raw, struck_of: fn(asked) {
      struck(channel_support.pressed_at_ms, asked)
    })
  let #(_state, _fired) =
    support.run_timers_finding_striking(
      caster: scene.caster,
      state:,
      effects: pressed,
      from_ms: channel_support.pressed_at_ms,
      until_ms: channel_support.pressed_at_ms + 5000,
      units: dict.new(),
      found_by: fn(_) { [] },
      struck_by: struck,
    )
  already_there.drained(
    from: asked_goes,
    because: "this process sends each go while it runs the cast",
  )
}

pub fn ricochet_strikes_and_bounces_at_its_one_go_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#(41_429, 41_811), #(54_836, 54_848)], fn(tier) {
    let #(ricochet, bounce) = tier
    let goes = goes_of(spell4_id: ricochet)
    let assert Ok(first) = list.find(goes, fn(go) { go.spell4_id == ricochet })
      as "Ricochet goes"
    assert first.damaged == [near]
      as "its damage row (94050, at tier 9 130643) strikes one foe, the nearest: its area row 404 takes 1"
    let bounces = list.filter(goes, fn(go) { go.spell4_id == bounce })
    let assert [child] = bounces
      as "its Proxy (94051, at tier 9 130644) starts one bounce"
    assert child.primary == near && list.contains(child.damaged, far)
      as "the bounce starts at the struck foe and damages the other one, 2 m from it (area row 453: 15 m)"
  })
}

/// A press of the plan's one ability by the class, every go answered by `struck`, and each
/// effect of the press and its timers as (time, effects).
fn pressed_through(
  spell4_id spell4_id: Int,
  class_id class_id: Int,
  struck struck: List(cast_state.Struck),
) -> #(channel_support.Scene, List(#(Int, List(Effect)))) {
  let scene =
    channel_support.channel_scene(
      spell: spell_tables.client_spell(spell4_id:),
      class_id:,
      holding: 0.0,
    )
  let struck_of = fn(_: cast_state.GoAsked) { struck }
  let #(state, raw, _) = channel_support.pressed(scene:)
  let #(state, pressed) =
    channel_support.answered(scene:, state:, effects: raw, struck_of:)
  let #(_, fired) =
    support.run_timers_each(
      caster: scene.caster,
      state:,
      effects: pressed,
      from_ms: channel_support.pressed_at_ms,
      struck_of:,
    )
  #(scene, [#(channel_support.pressed_at_ms, pressed), ..fired])
}

pub fn bum_rush_lowers_the_damage_its_caster_takes_for_3_seconds_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, steps) = pressed_through(spell4_id: 59_080, class_id: 1, struck: [])
  let started =
    list.flat_map(steps, fn(step) {
      list.map(support.property_starts(effects: step.1), fn(start) {
        #(step.0, start.0, start.1)
      })
    })
  let assert Ok(factor) = float32.of_column(1_060_655_596)
    as "dataBits02 of the three rows is 0.72"
  assert list.map(started, fn(start) {
      let assert unit_properties.Change(property:, multiplier:, ..) = start.2
        as "a property change"
      #(property, multiplier)
    })
    == [
      #(UnitProperty2Id(159), factor),
      #(UnitProperty2Id(160), factor),
      #(UnitProperty2Id(161), factor),
    ]
    as "rows 181020, 181022 and 181023: damage taken of each type times 0.72 (text 574658)"
  let sources = list.map(started, fn(start) { start.1 })
  let ended =
    list.flat_map(steps, fn(step) {
      list.map(support.caster_change_ends(effects: step.1), fn(source) {
        #(step.0, source)
      })
    })
  let assert [#(at, _, _), ..] = started as "the three changes start"
  assert list.map(sources, fn(source) { #(at + 3000, source) }) == ended
    as "each ends 3000 ms after it starts (durationTime)"
}

/// Every unit entry of every go of the steps as (unit, effect rows listed).
fn listed(steps: List(#(Int, List(Effect)))) -> List(#(Int, List(Int))) {
  list.flat_map(steps, fn(step) {
    list.flat_map(support.goes_in(effects: step.1), fn(go) {
      list.map(go.targets, fn(info) {
        #(
          info.unit_id,
          list.map(info.effects, fn(effect) { effect.spell4_effects_id }),
        )
      })
    })
  })
}

/// Whether a go lists the effect on the unit.
fn lists(
  steps steps: List(#(Int, List(Effect))),
  unit unit: Int,
  effect effect: Int,
) -> Bool {
  list.any(listed(steps), fn(entry) {
    entry.0 == unit && list.contains(entry.1, effect)
  })
}

/// The longest any timer of the steps runs.
fn longest_timer(steps: List(#(Int, List(Effect)))) -> Int {
  list.flat_map(steps, fn(step) {
    list.map(support.started_timers(effects: step.1), fn(timer) {
      step.0 + timer.1 - channel_support.pressed_at_ms
    })
  })
  |> list.fold(0, int.max)
}

pub fn a_facility_modification_row_is_listed_and_lasts_like_a_fluff_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(scene, on_the_foe) =
    pressed_through(
      spell4_id: 36_155,
      class_id: 3,
      struck: support.hits([near]),
    )
  assert lists(steps: on_the_foe, unit: near, effect: 178_041)
    as "Geist's row 178041 (targetFlags 4) is listed on the foe its area strikes"
  assert longest_timer(on_the_foe) == 15_000
    as "the cast's node lives for the row's durationTime"
  let #(_, on_the_caster) =
    pressed_through(
      spell4_id: 55_895,
      class_id: 3,
      struck: support.hits([near]),
    )
  assert lists(
    steps: on_the_caster,
    unit: scene.caster.unit_id,
    effect: 133_408,
  )
    as "tier 9's row 133408 (targetFlags 1) is listed on the caster"
}

/// The seed row and Ricochet's, planted into the plans of every ability.
fn planted() -> spell_plan.Plans {
  let tables = fixture_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let assert Ok(proxies) =
    server_proxy.select(
      rows: [spell_tables.volatility_row(), Row(25_626, 0, 35_741)],
      tables:,
      plans:,
    )
    as "both rows select"
  server_proxy.planted_into(plans:, proxies:)
}

/// An Engineer with nothing in its Volatility whose one ability is Ricochet.
fn engineer(in_combat in_combat: Bool) -> Caster {
  cast_state.Caster(
    ..support.caster(),
    abilities: [Spell4BaseId(25_626)],
    resources: support.holding(class_id: 2, value: 0.0),
    in_combat:,
  )
}

/// What the Volatility of a Ricochet press gives when the goes of the cast and its bounce
/// strike these foes.
fn gains(
  in_combat in_combat: Bool,
  foes foes: List(Int),
) -> List(List(class_resource.Gain)) {
  let caster = engineer(in_combat:)
  let plans = planted()
  let struck_of = fn(asked: cast_state.GoAsked) {
    case list.contains([Spell4Id(41_429), Spell4Id(41_811)], asked.spell4_id) {
      True -> support.hits(foes)
      False -> []
    }
  }
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state: cast_state.new(),
      caster:,
      bag_index: 0,
      target: 0,
      at: 1000,
    )
  let #(state, pressed) =
    support.answered_each(
      caster:,
      state:,
      effects: raw,
      at: 1000,
      struck_of:,
      rolls: [],
      poses: dict.new(),
    )
  let #(_, fired) =
    support.run_timers_each(
      caster:,
      state:,
      effects: pressed,
      from_ms: 1000,
      struck_of:,
    )
  list.flat_map([#(1000, pressed), ..fired], fn(step) {
    support.gains(effects: step.1)
  })
}

pub fn ricochet_gives_20_volatility_once_in_combat_and_none_out_of_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let once = [[Gain(slot: 1, amount: 20)]]
  assert gains(in_combat: True, foes: [near]) == once
    as "row 72569: 20 of vital 6, which is slot 1, with one foe"
  assert gains(in_combat: True, foes: [near, far, third]) == once
    as "one gain for each cast, not for each bounce or foe"
  assert gains(in_combat: False, foes: [near]) == []
    as "behind prerequisite 903: out of combat, none"
}
