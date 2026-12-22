//// The bolt of Engineer's Electrocute tier 9 (Spell4 55653), run through the cast rule and
//// the strike rule: a channel (channelInitialDelay 500, channelMaxTime 3000,
//// channelPulseTime 500 ms) whose pulses start 80426 on the caster, which starts 70410 on the
//// nearest foe; 70410 and 80424 then start each other on the next foe, 1 ms apart, while the
//// caster holds fewer than 5 casts of 80425 (Prerequisite 37947; its tooltip, text 489811:
//// "bounces up to $(spell=80425.sc) times between foes"). Times are in ms after the press.

import genesis_prime/data/table/id.{type Spell4Id, Spell4Id}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/spell_area
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/strike
import gleam/dict
import gleam/erlang/process
import gleam/list
import support/already_there
import support/cast_struck_support
import support/channel_support
import support/fixture_tables
import support/place_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/strike_support

const electrocute = 55_653

const first_bolt = Spell4Id(70_410)

const second_bolt = Spell4Id(80_424)

/// The child of each pulse that starts a chain.
const chain_start = Spell4Id(80_426)

/// The two foes: the caster stands at the origin, `near` 2 m ahead and `far` 4 m ahead,
/// 2 m apart.
const near = 10

const far = 11

/// One go the rule asked for: when, of which spell, its primary target and the units a
/// damage blow of the go was told to.
type Go {
  Go(after_ms: Int, spell4_id: Spell4Id, primary: Int, damaged: List(Int))
}

pub fn an_electrocute_chain_on_two_foes_hits_them_in_turn_for_six_goes_test() -> Nil {
  use <- owned_test.run(60_000)
  assert bolts(
      goes: run(
        until_after_ms: 1400,
        foes_at: fn(_) { two_foes() },
        deflecting: [],
      ),
    )
    == chain(from: 500)
    as "six goes 1 ms apart, the foes in turn, three damage blows on each"
}

pub fn an_electrocute_chain_with_one_foe_hits_it_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // A guess, from the tooltip's "between foes": no row says what a bounce with no other foe
  // does.
  assert bolts(
      goes: run(
        until_after_ms: 1400,
        foes_at: fn(_) { one_foe() },
        deflecting: [],
      ),
    )
    == [
      Go(after_ms: 500, spell4_id: first_bolt, primary: near, damaged: [near]),
    ]
    as "one blow and no bounce"
}

pub fn a_bounce_whose_next_foe_is_gone_hits_nobody_and_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  // The far foe is gone when the bounce to it, pending 1 ms, goes.
  let goes =
    run(
      until_after_ms: 1400,
      foes_at: fn(after_ms) {
        case after_ms > 500 {
          True -> one_foe()
          False -> two_foes()
        }
      },
      deflecting: [],
    )
  assert bolts(goes:)
    == [
      Go(after_ms: 500, spell4_id: first_bolt, primary: near, damaged: [near]),
      Go(after_ms: 501, spell4_id: second_bolt, primary: far, damaged: []),
    ]
    as "the bounce's go hits nobody and starts no further one"
}

pub fn a_bounce_whose_next_foe_deflects_it_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  // The near foe stands in the area of the bounce the far foe deflects, so a chain that
  // reads only the other units would go on to it.
  let goes =
    run(until_after_ms: 1400, foes_at: fn(_) { two_foes() }, deflecting: [far])
  assert bolts(goes:)
    == [
      Go(after_ms: 500, spell4_id: first_bolt, primary: near, damaged: [near]),
      Go(after_ms: 501, spell4_id: second_bolt, primary: far, damaged: [far]),
    ]
    as "the foe that deflects the bolt passes it to nobody"
}

pub fn electrocute_tier_nine_starts_a_chain_every_second_of_its_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 178592 starts 80426 at a pulse only while the caster is not under 80426
  // (Prerequisite 37948), which lasts 751 ms, so every other pulse of 500 ms starts one.
  // 80425 lasts 501 ms, so each chain starts its count at none.
  let goes =
    run(until_after_ms: 5000, foes_at: fn(_) { two_foes() }, deflecting: [])
  assert list.filter_map(goes, fn(go) {
      case go.spell4_id == chain_start {
        True -> Ok(go.after_ms)
        False -> Error(Nil)
      }
    })
    == [500, 1500, 2500]
    as "three chains start over the 3 s channel"
  assert bolts(goes:)
    == list.flat_map([500, 1500, 2500], fn(start) { chain(from: start) })
    as "each chain is six goes on the two foes in turn"
}

/// The six goes of a chain that starts `from` on two foes.
fn chain(from from: Int) -> List(Go) {
  list.index_map(
    [
      #(first_bolt, near),
      #(second_bolt, far),
      #(first_bolt, near),
      #(second_bolt, far),
      #(first_bolt, near),
      #(second_bolt, far),
    ],
    fn(hop, index) {
      Go(after_ms: from + index, spell4_id: hop.0, primary: hop.1, damaged: [
        hop.1,
      ])
    },
  )
}

/// The goes of the two spells that bounce, in the order they were asked.
fn bolts(goes goes: List(Go)) -> List(Go) {
  list.filter(goes, fn(go) {
    go.spell4_id == first_bolt || go.spell4_id == second_bolt
  })
}

fn one_foe() -> List(#(Int, shown.Shown)) {
  [#(near, strike_support.foe_at(x: 0.0, z: -2.0))]
}

fn two_foes() -> List(#(Int, shown.Shown)) {
  [#(far, strike_support.foe_at(x: 0.0, z: -4.0)), ..one_foe()]
}

/// An Engineer at the origin presses Electrocute and every timer due by `until_after_ms`
/// fires, each go striking the units the strike rule selects among the foes standing at its
/// time, each unit of `deflecting` deflecting the goes whose primary target it is: every go
/// asked, in order.
fn run(
  until_after_ms until_after_ms: Int,
  foes_at foes_at: fn(Int) -> List(#(Int, shown.Shown)),
  deflecting deflecting: List(Int),
) -> List(Go) {
  let scene =
    channel_support.channel_scene(
      spell: spell_tables.client_spell(spell4_id: electrocute),
      class_id: 2,
      holding: 100.0,
    )
  let caster =
    cast_state.Caster(
      ..scene.caster,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
    )
  let scene = channel_support.Scene(..scene, caster:)
  let areas = spell_area.areas(tables: fixture_tables.shared())
  let asked_goes = process.new_subject()
  let struck = fn(at_ms, asked: cast_state.GoAsked) {
    let after_ms = at_ms - channel_support.pressed_at_ms
    let selection =
      strike.select(
        asked:,
        attacker: strike_support.attacker(),
        picture: dict.from_list(foes_at(after_ms)),
        areas:,
        now_ms: at_ms,
      )
    process.send(
      asked_goes,
      Go(
        after_ms:,
        spell4_id: asked.spell4_id,
        primary: asked.primary_target,
        damaged: damaged_by(selection:),
      ),
    )
    let #(deflected, hit) =
      selection.units
      |> list.map(fn(aimed) { aimed.unit_id })
      |> list.partition(fn(unit_id) {
        unit_id == asked.primary_target && list.contains(deflecting, unit_id)
      })
    list.append(
      support.hits(hit),
      list.map(deflected, fn(unit_id) { cast_state.Deflected(unit_id:) }),
    )
  }
  let #(state, raw, _) = channel_support.pressed(scene:)
  let #(state, pressed) =
    channel_support.answered(scene:, state:, effects: raw, struck_of: fn(asked) {
      struck(channel_support.pressed_at_ms, asked)
    })
  let #(_state, _fired) =
    support.run_timers_finding_striking(
      caster:,
      state:,
      effects: pressed,
      from_ms: channel_support.pressed_at_ms,
      until_ms: channel_support.pressed_at_ms + until_after_ms,
      units: dict.new(),
      found_by: fn(_) { [] },
      struck_by: struck,
    )
  already_there.drained(
    from: asked_goes,
    because: "this process sends each go while it runs the cast",
  )
}

/// The units the strike the go begins tells a damage blow.
fn damaged_by(selection selection: strike.Selection) -> List(Int) {
  let #(_, effects) = cast_struck_support.begun(selection:)
  list.filter_map(effects, fn(effect) {
    case effect {
      strike.TellStrike(unit_id:, tell: strike_tell.Strike(offence:, ..), ..) ->
        case offence.blows {
          [] -> Error(Nil)
          [_, ..] -> Ok(unit_id)
        }
      _ -> Error(Nil)
    }
  })
}
