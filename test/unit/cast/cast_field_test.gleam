//// A player's field (castMethod 3, ChanneledField) acts at every pulse of its channel:
//// Energy Auger's field 34458 (channelInitialDelay 500, channelMaxTime 3000,
//// channelPulseTime 500 ms) and Restraint's field 38836 (0, 4000, 1000), each started by
//// a Proxy of the pressed ability. The client counts (max - delay + pulse) / pulse gos
//// (`0x14053d1f0`) and keeps a channel record for a ChanneledField as for a Channeled
//// spell (`0x14055e180`). Times are in ms after the press.

import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{Now}
import genesis_prime/shared/combat/area.{Point, Pose}
import genesis_prime/shared/spell/spell_area
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect} as cast_state
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/strike.{Attacker}
import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/already_there
import support/channel_support.{type Scene}
import support/fixture_tables
import support/place_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/strike_support

/// Energy Auger (Spell4 34426), whose Proxy row 68153 starts the field 34458.
const energy_auger = 34_426

const auger_field = 34_458

/// Restraint (Spell4 32815), whose Proxy row 65597 starts the field 38836.
const restraint = 32_815

const restraint_field = 38_836

/// The unit Restraint's go strikes, on which its field is cast.
const foe = 10

/// The go times of the two fields' channel records.
const auger_pulses = [500, 1000, 1500, 2000, 2500, 3000]

const restraint_pulses = [0, 1000, 2000, 3000, 4000]

pub fn energy_auger_field_sends_six_gos_then_finishes_test() -> Nil {
  use <- owned_test.run(10_000)
  let run = channel_support.run_channel(scene: auger())
  let field =
    field_cast(effects: channel_support.effects(run:), of: auger_field)
  let steps = list.map(run.steps, fn(step) { #(step.after_ms, step.effects) })
  assert gos_of(steps:, cast_id: field) == auger_pulses
    as "opcode.0x7f4: one go at each pulse of channel 500/3000/500"
  assert finishes_of(steps:, cast_id: field) == [3000]
    as "opcode.0x7fe: one, with the last go and none at the start"
}

pub fn restraint_field_strikes_and_roots_at_each_of_five_pulses_test() -> Nil {
  use <- owned_test.run(10_000)
  // Text 243885: the field damages and roots every second. Spell4Effects 84027 is its
  // damage row and 84023 its crowd-control row.
  let struck =
    selections(
      goes: restraint_goes(),
      attacker: strike_support.attacker(),
      units: fn(_) { [#(foe, strike_support.foe_at(x: 0.0, z: -3.0))] },
    )
    |> list.map(fn(struck) {
      let #(after_ms, selection) = struck
      #(
        after_ms,
        unit_ids(selection:),
        list.any(selection.blows, fn(blow) {
          blow.effect_id == Spell4EffectsId(84_027)
        }),
        list.any(selection.controls, fn(control) {
          control.effect_id == Spell4EffectsId(84_023)
        }),
      )
    })
  assert struck
    == list.map(restraint_pulses, fn(after_ms) {
      #(after_ms, [foe], True, True)
    })
    as "each of the five gos strikes the foe with the damage and the root"
}

pub fn energy_auger_field_stays_where_it_was_placed_test() -> Nil {
  use <- owned_test.run(10_000)
  // The caster stands at the origin facing -z, presses, and is 200 m away from 500 ms.
  let goes =
    field_goes(scene: auger(), of: auger_field, before: fn(after_ms, caster) {
      case after_ms >= 500 {
        True -> standing(caster:, x: 200.0)
        False -> caster
      }
    })
  let moved =
    Attacker(
      ..strike_support.attacker(),
      pose: Pose(at: Point(x: 200.0, z: 0.0), yaw: 0.0),
      place: place_at(x: 200.0),
    )
  // TelegraphDamage 717 targetTypeFlags 8: the rectangle stays at the place held when the
  // field was cast. One foe 10 m ahead of that place, one 10 m ahead of the caster now.
  let struck =
    selections(goes:, attacker: moved, units: fn(_) {
      [
        #(foe, strike_support.foe_at(x: 0.0, z: -10.0)),
        #(11, strike_support.foe_at(x: 200.0, z: -10.0)),
      ]
    })
    |> list.map(fn(struck) { #(struck.0, unit_ids(selection: struck.1)) })
  assert struck == list.map(auger_pulses, fn(after_ms) { #(after_ms, [foe]) })
    as "every pulse strikes at the place the field was put, not by the caster"
}

pub fn restraint_field_follows_its_foe_test() -> Nil {
  use <- owned_test.run(10_000)
  // TelegraphDamage 4755 targetTypeFlags 2: the 5 m circle is on the field's target. The
  // foe is further off at each pulse; unit 11 stays where the foe was first struck.
  let struck =
    selections(
      goes: restraint_goes(),
      attacker: strike_support.attacker(),
      units: fn(after_ms) {
        let away = 20.0 +. int.to_float(after_ms / 100)
        [
          #(foe, strike_support.foe_at(x: 0.0, z: 0.0 -. away)),
          #(11, strike_support.foe_at(x: 0.0, z: -3.0)),
        ]
      },
    )
    |> list.map(fn(struck) {
      let #(after_ms, selection) = struck
      #(after_ms, selection.asked.primary_target, unit_ids(selection:))
    })
  assert struck
    == list.map(restraint_pulses, fn(after_ms) { #(after_ms, foe, [foe]) })
    as "every pulse is centred on the foe where it now stands"
}

pub fn moving_or_pressing_another_ability_leaves_the_field_pulsing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client ends no field for a move or for another press (the fact file's entry for
  // a move during a cast). Kick (bag index 4 here) is pressed with the field's second
  // pulse, and the caster stands 50 m from the press place at every timer.
  let scene = channel_support.with_the_other_abilities(scene: auger())
  let kick = 4
  let moved = standing(caster: scene.caster, x: 50.0)
  let #(state, raw, _) = channel_support.pressed(scene:)
  let #(state, pressed) =
    channel_support.answered(scene:, state:, effects: raw, struck_of: fn(_) {
      []
    })
  let #(_, steps, _) =
    support.run_timers_checked(
      caster: moved,
      state:,
      pending: support.due_of(
        effects: pressed,
        now_ms: channel_support.pressed_at_ms,
      ),
      until_ms: channel_support.pressed_at_ms + 10_000,
      after: fn(state, caster, due) {
        case due - channel_support.pressed_at_ms {
          1000 ->
            support.pressed_in(
              plans: scene.plans,
              state:,
              caster:,
              bag_index: kick,
              target: support.target_the_client_sends(
                caster:,
                plans: scene.plans,
                bag_index: kick,
              ),
              at: due,
            )
          _ -> #(state, [])
        }
      },
    )
  let timed =
    list.map(steps, fn(step) {
      #(step.0 - channel_support.pressed_at_ms, step.1)
    })
  let all = list.flat_map([#(0, pressed), ..timed], fn(step) { step.1 })
  let field = field_cast(effects: all, of: auger_field)
  assert gos_of(steps: timed, cast_id: field) == auger_pulses
    as "the field goes at every pulse"
  // The caster is sent no 0x7ff of its own press: its 0x7fd confirms it.
  let confirmed_at =
    list.flat_map(timed, fn(step) {
      list.map(support.confirmed_in(effects: step.1), fn(_) { step.0 })
    })
  assert confirmed_at == [1000] as "the other ability was cast"
}

pub fn caster_death_finishes_the_field_and_no_later_pulse_acts_test() -> Nil {
  use <- owned_test.run(10_000)
  // A guess: no client function read says what a field does when its caster dies.
  let scene = auger()
  let run =
    channel_support.run_scripted(
      scene:,
      until_after_ms: Some(1000),
      before: fn(_, caster) { caster },
      leaves_open: fn(_) { False },
    )
  let field =
    field_cast(effects: channel_support.effects(run:), of: auger_field)
  let #(state, died) =
    cast.died(
      cast: run.state,
      caster: support.dead_caster(),
      now: Now(monotonic_ms: channel_support.pressed_at_ms + 1200, filetime: 0),
    )
  assert list.contains(
    support.finished_ids(support.writes(effects: died)),
    field,
  )
    as "opcode.0x7fe: the death ends the field's cast"
  let #(_, later, _) =
    support.run_timers_checked(
      caster: support.dead_caster(),
      state:,
      pending: list.map(run.started, fn(started) {
        #(channel_support.pressed_at_ms + started.1, started.0)
      }),
      until_ms: channel_support.pressed_at_ms + 10_000,
      after: fn(state, _, _) { #(state, []) },
    )
  assert gos_of(steps: later, cast_id: field) == []
    as "no pulse acts after the death, whichever timer still fires"
}

fn auger() -> Scene {
  at_the_origin(channel_support.channel_scene(
    spell: spell_tables.client_spell(spell4_id: energy_auger),
    class_id: 2,
    holding: 100.0,
  ))
}

/// Restraint by an Esper whose every go strikes the foe.
fn restraint_on_a_foe() -> Scene {
  let scene =
    at_the_origin(channel_support.channel_scene(
      spell: spell_tables.client_spell(spell4_id: restraint),
      class_id: 3,
      holding: 100.0,
    ))
  channel_support.Scene(..scene, struck: support.hits([foe]))
}

/// The scene with its caster where `strike_support.attacker` stands: the origin, facing
/// -z.
fn at_the_origin(scene: Scene) -> Scene {
  channel_support.Scene(..scene, caster: standing(caster: scene.caster, x: 0.0))
}

fn place_at(x x: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: 5967, x:, y: 0.0, z: 0.0)
}

fn standing(caster caster: Caster, x x: Float) -> Caster {
  cast_state.Caster(..caster, place: place_at(x:))
}

/// The cast id of the one cast of the spell that the effects start.
fn field_cast(effects effects: List(Effect), of spell4_id: Int) -> Int {
  let assert [start] =
    list.filter(support.started_in(effects:), fn(start) {
      start.spell4_id == spell4_id
    })
    as "one cast of the field starts"
  start.cast_id
}

/// The time of each step, once for each time `ids_in` reads the cast from its effects.
fn times_of(
  steps steps: List(#(Int, List(Effect))),
  cast_id cast_id: Int,
  ids_in ids_in: fn(List(Effect)) -> List(Int),
) -> List(Int) {
  list.flat_map(steps, fn(step) {
    ids_in(step.1)
    |> list.filter(fn(id) { id == cast_id })
    |> list.map(fn(_) { step.0 })
  })
}

/// The time of each 0x7f4 of the cast, whatever its phase.
fn gos_of(
  steps steps: List(#(Int, List(Effect))),
  cast_id cast_id: Int,
) -> List(Int) {
  times_of(steps:, cast_id:, ids_in: fn(effects) {
    list.map(support.goes_in(effects:), fn(go) { go.cast_id })
  })
}

/// The time of each 0x7fe of the cast.
fn finishes_of(
  steps steps: List(#(Int, List(Effect))),
  cast_id cast_id: Int,
) -> List(Int) {
  times_of(steps:, cast_id:, ids_in: fn(effects) {
    support.finished_ids(support.writes(effects:))
  })
}

/// Restraint's gos (`field_goes`), with nothing changing the caster.
fn restraint_goes() -> List(#(Int, cast_state.GoAsked)) {
  field_goes(
    scene: restraint_on_a_foe(),
    of: restraint_field,
    before: fn(_, caster) { caster },
  )
}

/// What the rule selects at each go, for the attacker and the units standing at its time.
fn selections(
  goes goes: List(#(Int, cast_state.GoAsked)),
  attacker attacker: strike.Attacker,
  units units: fn(Int) -> List(#(Int, shown.Shown)),
) -> List(#(Int, strike.Selection)) {
  let areas = spell_area.areas(tables: fixture_tables.shared())
  list.map(goes, fn(go) {
    let #(after_ms, asked) = go
    let selection =
      strike.select(
        asked:,
        attacker:,
        picture: dict.from_list(units(after_ms)),
        areas:,
        now_ms: channel_support.pressed_at_ms + after_ms,
      )
    #(after_ms, selection)
  })
}

fn unit_ids(selection selection: strike.Selection) -> List(Int) {
  list.map(selection.units, fn(aimed) { aimed.unit_id })
}

/// Each go the rule asks of the spell when the scene is pressed, with its time: a go
/// asked at once with the press, which the run's steps do not list, and each timer's.
/// `before` changes the caster at the time a timer is due, given after the press.
fn field_goes(
  scene scene: Scene,
  of spell4_id: Int,
  before before: fn(Int, Caster) -> Caster,
) -> List(#(Int, cast_state.GoAsked)) {
  let asked_at_once = process.new_subject()
  let #(state, raw, _) = channel_support.pressed(scene:)
  let #(state, pressed) =
    channel_support.answered(scene:, state:, effects: raw, struck_of: fn(asked) {
      process.send(asked_at_once, asked)
      scene.struck
    })
  let #(_, fired, _) =
    support.run_timers_scripted(
      caster: scene.caster,
      state:,
      effects: pressed,
      from_ms: channel_support.pressed_at_ms,
      struck: scene.struck,
      until_ms: None,
      before: fn(at_ms, caster) {
        before(at_ms - channel_support.pressed_at_ms, caster)
      },
      leaves_open: fn(_) { False },
    )
  let at_once =
    already_there.drained(
      from: asked_at_once,
      because: "this process sends each ask while it runs the press",
    )
    |> list.map(fn(asked) { #(0, asked) })
  let later =
    list.flat_map(fired, fn(step) {
      list.map(step.asked, fn(asked) {
        #(step.at_ms - channel_support.pressed_at_ms, asked)
      })
    })
  list.filter(list.append(at_once, later), fn(go) {
    { go.1 }.spell4_id == Spell4Id(spell4_id)
  })
}
