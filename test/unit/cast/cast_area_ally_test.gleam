//// What an area gives the allies inside it and takes from them: heals that wait or tick,
//// and the field, a cast of method 10 with an end that is looked at again until it ends.
//// Expected values come from these places.
//// - `opcode.0x7f4.effect_delay`: the client shows a delayed heal of a 0x7f4 after its delay.
//// - `opcode.0x7f4.instance_count`: a later 0x7f4 of a cast adds a unit that had no node,
////   and restarts the buff's time of a unit that had one.
//// - `opcode.0x811`: the client takes a cast off the units it names.
//// - The server's guesses: flag 0x20 of `Spell4TargetMechanics.flags` makes the caster one
////   of the area's units (`target_mechanic.counts_caster`), a field is looked at every 500
////   ms, a unit inside keeps its place, and of two fields of one caster and one stack a unit
////   keeps the one of higher stackPriority, then the later one.
//// The spells are planted in the shape of the client's rows named beside each. The caster
//// is unit 7 and the allies are players 40 to 43. Every press is at 1000, and a field lasts
//// 10 000 ms.

import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_damage_description.{
  SpellDamageDescription,
}
import genesis_prime/data/message/spell_go
import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/spell4_effects
import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/shared/combat/heal_parts
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{type Spell, Always, Spell}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/target_mechanic.{Targeting}
import genesis_prime/shared/spell/ticking
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/unit_casts
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/sight/player_state.{type PlayerState, PlayerState}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/strike
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/set
import support/ally_press_support as ally_press
import support/channel_support
import support/client_tables
import support/place_support
import support/player_state_support
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/strike_support
import unitest

const me = 7

/// The area buff: a `StruckChange` that lasts until removed, as Defense Grid's row 129039.
const buff = 129_039

/// The row that keeps a node on the caster, as Defense Grid's Fluff 175201.
const marker = 175_201

fn allies() -> List(Int) {
  [40, 41, 42, 43]
}

fn caster() -> Caster {
  ally_press.esper_seeing(players: allies())
}

fn area_buff() -> spell_plan.Kind {
  let row = support.armor_modifier_row(id: buff, aim: spell_plan.AimsAtArea)
  spell_plan.ModifierEffect(
    spell_plan.PropertyModifier(
      ..row,
      row: lasting.LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
    ),
  )
}

fn caster_marker() -> spell_plan.Kind {
  spell_plan.LastingEffect(spell_plan.Lasting(
    effect_id: Spell4EffectsId(marker),
    phase_flags: -1,
    aim: spell_plan.AimsAtPrimaryTarget,
    row: lasting.LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
    condition: Always,
    tag: spend.always,
  ))
}

/// A field of base `base` in the stack group of Defense Grid (1523) with these rows.
fn field(
  spell4_id spell4_id: Int,
  base base: Int,
  group group: Int,
  priority priority: Int,
  kinds kinds: List(spell_plan.Kind),
) -> Spell {
  Spell(
    ..support.with_effects(spell: support.child(spell4_id:, base:), kinds:),
    method: spell_plan.OtherMethod(id: 10),
    class: spell_plan.BuffDispellable,
    aura_ms: Some(10_000),
    targeting: Targeting(
      kind: target_mechanic.Caster,
      mechanics_flags: 41,
      valid_targets: 0,
    ),
    outlives_caster: True,
    stack: lasting.Stack(
      group_id: group,
      cap: 1,
      kind: lasting.SharedByCasters,
      priority:,
    ),
  )
}

/// Defense Grid's shape: the buff on the area and the marker on the caster.
fn grid() -> Spell {
  field(spell4_id: 250_100, base: 3, group: 1523, priority: 500, kinds: [
    caster_marker(),
    area_buff(),
  ])
}

fn hit(unit_id: Int, unit: cast_state.HitUnit) -> cast_state.Struck {
  support.hit_with(unit_id:, unit:, descriptions: [], controls: [], ticking: [])
}

/// The units a go's round holds: the caster where the area counts it, and each ally.
fn found(units units: List(Int)) -> List(cast_state.Struck) {
  list.map(units, fn(unit_id) {
    case unit_id == me {
      True -> hit(me, cast_state.HitCaster(heals: []))
      False -> hit(unit_id, cast_state.HitOtherPlayer(heals: []))
    }
  })
}

fn bag_of(spell: Spell) -> Int {
  case spell.spell4_base_id {
    Spell4BaseId(3) -> 11
    _ -> 20
  }
}

/// The press of the spell and its go, answered with `struck`: the state, the cast id and
/// the effects. A field is started here as the child of a pressed spell's Proxy on the caster,
/// as Mind Over Body's 71011 is, and the cast id is the child's; the press of a field itself,
/// as Defense Grid's, is `a_warriors_field_and_a_medics_shield_reach_an_ally_on_the_wire_test`.
fn cast_at(
  state state: State,
  spell spell: Spell,
  struck struck: List(cast_state.Struck),
  at ms: Int,
) -> #(State, Int, List(Effect)) {
  let pressed_spell = case spell.method {
    spell_plan.OtherMethod(..) -> parent_of(spell)
    _ -> spell
  }
  let plans =
    support.with_spells(plans: support.plans(), spells: [pressed_spell])
  let #(state, pressed) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster: caster(),
      bag_index: bag_of(pressed_spell),
      target: 0,
      at: ms,
    )
  let #(state, went) = gone(state:, effects: pressed, spell:, struck:, at: ms)
  let assert Ok(asked) =
    list.find(support.goes_asked(list.append(pressed, went)), fn(asked) {
      asked.spell4_id == spell.spell4_id
    })
    as "the spell's go is asked"
  #(state, asked.cast_id, list.append(pressed, went))
}

/// Each go the effects ask, answered: the spell's with `struck`, any other with nobody, and
/// the goes those answers ask the same way.
fn gone(
  state state: State,
  effects effects: List(Effect),
  spell spell: Spell,
  struck struck: List(cast_state.Struck),
  at ms: Int,
) -> #(State, List(Effect)) {
  list.fold(support.goes_asked(effects), #(state, []), fn(so_far, asked) {
    let #(state, done) = so_far
    let #(state, went) =
      support.went(
        cast: state,
        caster: caster(),
        now: support.at(ms:),
        cast_id: asked.cast_id,
        phase: asked.phase,
        struck: case asked.spell4_id == spell.spell4_id {
          True -> struck
          False -> []
        },
      )
    let #(state, more) = gone(state:, effects: went, spell:, struck:, at: ms)
    #(state, list.flatten([done, went, more]))
  })
}

/// A spell of the field's bag slot whose Proxy casts the field on the caster at the go.
fn parent_of(spell: Spell) -> Spell {
  let Spell4BaseId(base) = spell.spell4_base_id
  casting(
    parent: support.child(spell4_id: 250_000 + base, base:),
    child: spell,
    target: spell_plan.OnCaster,
  )
}

/// `parent` with one Proxy that casts `child` at the go, aimed by `target`.
fn casting(
  parent parent: Spell,
  child child: Spell,
  target target: spell_plan.ProxyTarget,
) -> Spell {
  support.with_effects(spell: parent, kinds: [
    spell_plan.ProxyEffect(spell_plan.Proxy(
      effect_id: Spell4EffectsId(90_010),
      delay_ms: 0,
      phase_flags: -1,
      condition: Always,
      tag: spend.always,
      target:,
      spell: child,
      ability: None,
      gains: [],
      period: None,
    )),
  ])
}

fn look_timers(state state: State) -> List(TimerId) {
  dict.to_list(state.timers)
  |> list.filter_map(fn(entry) {
    case entry.1 {
      cast_state.FieldLook(..) -> Ok(entry.0)
      _ -> Error(Nil)
    }
  })
}

fn look_timer(state state: State, cast_id cast_id: Int) -> TimerId {
  let assert Ok(timer) =
    list.find(look_timers(state:), fn(timer) {
      dict.get(state.timers, timer) == Ok(cast_state.FieldLook(cast_id:))
    })
    as "the field is to be looked at again"
  timer
}

/// The field's look at `ms`, finding `inside` in the area's order with `places` places.
fn look(
  state state: State,
  cast_id cast_id: Int,
  caster caster: Caster,
  inside inside: List(Int),
  places places: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  let #(state, fired) =
    support.fired_raw_as(
      caster:,
      state:,
      timer: look_timer(state:, cast_id:),
      at: ms,
    )
  let assert [asked] =
    list.filter_map(fired, fn(effect) {
      case effect {
        cast_state.FindFieldUnits(asked:) -> Ok(asked)
        _ -> Error(Nil)
      }
    })
    as "the look asks who is inside"
  let #(state, answered) =
    cast.field_looked(
      cast: state,
      caster: fn() { caster },
      asked:,
      inside:,
      places:,
      now: support.at(ms:),
    )
  #(state, list.append(fired, answered))
}

/// The buff starts told to other players, by unit.
fn starts(effects effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.OtherPlayerChangeStarts(address:, source:, ..)
        if source.effect_id.value == buff
      -> Ok(address.unit_id)
      _ -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
}

/// The buff ends told to other players, by unit.
fn ends(effects effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.OtherPlayerChangeEnds(address:, source:)
        if source.effect_id.value == buff
      -> Ok(address.unit_id)
      _ -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
}

/// How many times the caster's own buff starts and ends.
fn own(effects effects: List(Effect)) -> #(Int, Int) {
  let started =
    list.count(effects, fn(effect) {
      case effect {
        cast_state.CasterChangeStarts(source:, ..) ->
          source.effect_id.value == buff
        _ -> False
      }
    })
  let ended =
    list.count(effects, fn(effect) {
      case effect {
        cast_state.CasterChangeEnds(source:) -> source.effect_id.value == buff
        _ -> False
      }
    })
  #(started, ended)
}

/// The units the 0x7f4 frames of the effects name, in id order.
fn named(effects effects: List(Effect)) -> List(Int) {
  case support.frames_of(message_id: spell_go.message_id, effects:) {
    [] -> []
    _ -> list.map(support.listed_by_unit(effects:), fn(unit) { unit.0 })
  }
}

/// The units the 0x811 frames of the effects name, in id order.
fn taken_off(effects effects: List(Effect)) -> List(Int) {
  support.removed_targets(support.writes(effects))
  |> list.flat_map(fn(removed) { removed.1 })
  |> list.sort(int.compare)
}

/// One look of a walk: who is inside, in the area's order, and what it gives and takes.
type Look {
  Look(why: String, inside: List(Int), gains: List(Int), loses: List(Int))
}

fn walked(
  state state: State,
  cast_id cast_id: Int,
  places places: Int,
  looks looks: List(Look),
) -> State {
  let #(state, _) =
    list.fold(looks, #(state, 1500), fn(so_far, row) {
      let #(state, ms) = so_far
      let #(state, effects) =
        look(
          state:,
          cast_id:,
          caster: caster(),
          inside: row.inside,
          places:,
          at: ms,
        )
      assert starts(effects:) == row.gains as row.why
      assert named(effects:) == row.gains as row.why
      assert ends(effects:) == row.loses as row.why
      assert taken_off(effects:) == row.loses as row.why
      #(state, ms + 500)
    })
  state
}

// ---- heals ----

pub fn the_go_lists_an_allys_delayed_heal_with_its_delay_test() -> Nil {
  use <- owned_test.run(5000)
  // A heal of the caster and the area that waits 10 ms, as Shield Surge's row 55294.
  let heal =
    support.heal_row(
      id: 55_294,
      vital: effect_kind.Shield,
      aim: spell_plan.AimsAtCasterAndArea,
      delay_ms: 10,
      condition: Always,
      formula: support.mind_over_body_formula(),
    )
  let spell =
    support.with_effects(
      spell: support.child(spell4_id: 250_101, base: 3),
      kinds: [
        spell_plan.HealEffect(heal),
      ],
    )
  let spell =
    Spell(
      ..spell,
      targeting: Targeting(
        kind: target_mechanic.Caster,
        mechanics_flags: 41,
        valid_targets: 0,
      ),
    )
  let answered =
    hit(
      40,
      cast_state.HitOtherPlayer(heals: [
        strike_tell.HealLanded(
          effect_id: Spell4EffectsId(55_294),
          vital: effect_kind.Shield,
          split: heal_parts.Split(
            amount: 50,
            shield: 50,
            health: 0,
            overheal: 0,
          ),
          critical: False,
        ),
      ]),
    )
  let #(_, _, effects) =
    cast_at(state: cast_state.new(), spell:, struck: [answered], at: 1000)
  assert list.key_find(support.listed_with_delays(effects:), 40)
    == Ok([#(55_294, 10)])
    as "opcode.0x7f4.effect_delay: the ally's entry carries the row's delay of 10 ms"
}

/// The spell of Spell4 `spell4_id` among the plans and the children their Proxies start.
fn planned(spell4_id spell4_id: Int) -> Spell {
  let tables = client_tables.shared()
  let roots =
    list.flatten([
      dict.values(spell_plan.plans_with_later(tables:)),
      dict.values(spell_plan.tier_plans(tables:)),
    ])
  let assert Ok(spell) =
    list.flat_map(roots, spell_plan.tree(_, started: fn(_) { True }))
    |> list.find(fn(spell) { spell.spell4_id == Spell4Id(spell4_id) })
    as "the spell is planned"
  spell
}

/// The ticks of the cast's heal rows from the go at 1000 to the last: each as the time and
/// the unit, in order, for a caster that sees every ally. An ally's tick asks its connection
/// and the caster's own is applied at once.
fn ticks(
  state state: State,
  waiting waiting: List(#(Int, TimerId)),
  told told: List(#(Int, Int)),
) -> List(#(Int, Int)) {
  case list.sort(waiting, fn(a, b) { int.compare(a.0, b.0) }) {
    [] -> list.reverse(told)
    [#(ms, timer), ..rest] -> {
      let #(state, effects) =
        support.fired_raw_as(caster: caster(), state:, timer:, at: ms)
      let asked =
        list.filter_map(effects, fn(effect) {
          case effect {
            cast_state.TickStrike(asked:) -> Ok(asked)
            _ -> Error(Nil)
          }
        })
      let on_the_caster =
        list.filter_map(effects, fn(effect) {
          case effect {
            cast_state.CasterChangeStarts(change: cast_state.Heal(..), ..) ->
              Ok(#(ms, me))
            _ -> Error(Nil)
          }
        })
      let #(state, effects) =
        list.fold(asked, #(state, effects), fn(so_far, tick) {
          let #(state, more) =
            cast.ticked(
              cast: so_far.0,
              caster: caster(),
              now: support.at(ms:),
              asked: tick,
              // The unit's connection answers the tick; a round with no answer is a unit
              // that is gone, whose ticks stop.
              struck: Some(hit(
                tick.unit_id,
                cast_state.HitOtherPlayer(heals: []),
              )),
            )
          #(state, list.append(so_far.1, more))
        })
      let more =
        list.map(support.started_timers(effects:), fn(started) {
          #(ms + started.1, started.0)
        })
      ticks(
        state:,
        waiting: list.append(rest, more),
        told: list.flatten([
          list.reverse(list.map(asked, fn(tick) { #(ms, tick.unit_id) })),
          on_the_caster,
          told,
        ]),
      )
    }
  }
}

type OverTime {
  OverTime(why: String, spell4_id: Int, at: List(Int))
}

pub fn a_heal_over_time_at_the_area_ticks_on_each_ally_chosen_at_the_go_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let areas = spell_area.areas(tables: client_tables.shared())
  list.each(
    [
      OverTime(
        "Astral Infusion (row 85062: every 1000 ms for 5000 ms), whose spell has no instant heal at the area",
        35_870,
        [2000, 3000, 4000, 5000, 6000],
      ),
      OverTime(
        "Dual Shock's heal at tier 9 (row 203952: after 1000 ms, every 1000 ms for 3000 ms; \"to yourself and allies\", text 575344)",
        52_075,
        [3000, 4000, 5000],
      ),
    ],
    fn(row) {
      // Who the go chooses: the ally that stands 1 m ahead of the caster.
      let selection =
        strike.select(
          asked: cast_state.GoAsked(
            cast_id: 5,
            phase: 0,
            spell4_id: Spell4Id(row.spell4_id),
            primary_target: me,
            spent: None,
            started_at: strike_support.start_pose(),
            fired: False,
          ),
          attacker: attacker(sight: [40], group_id: 0),
          picture: dict.from_list([
            #(40, ally_at(1.0, player_state_support.a_player())),
          ]),
          areas:,
          now_ms: 1000,
        )
      assert list.map(selection.players, fn(player) { player.unit_id })
        |> list.contains(40)
        as { row.why <> ": the go chooses the ally" }
      // Its ticks: on the ally chosen at the go, wherever it stands, and not on the ally
      // 41, which the caster sees and the go did not choose.
      let spell =
        Spell(
          ..planned(row.spell4_id),
          spell4_base_id: Spell4BaseId(3),
          costs: [],
          requirements: [],
          caster_cast: spell_plan.NoCasterCast,
          weapon: spell_plan.NoWeaponNeeded,
          cooldown_ms: 0,
        )
      let #(state, _, effects) =
        cast_at(state: cast_state.new(), spell:, struck: found([40]), at: 1000)
      let waiting =
        list.map(support.started_timers(effects:), fn(started) {
          #(1000 + started.1, started.0)
        })
      let told = ticks(state:, waiting:, told: [])
      let times_on = fn(unit_id) {
        list.filter_map(told, fn(tick) {
          case tick.1 == unit_id {
            True -> Ok(tick.0)
            False -> Error(Nil)
          }
        })
      }
      assert times_on(40) == row.at
        as { row.why <> ": each of its ticks is told to the ally" }
      assert times_on(me) == row.at
        as { row.why <> ": and each is applied to the caster" }
      assert !list.any(told, fn(tick) { tick.1 == 41 })
        as { row.why <> ": an ally that came in after the go gets none" }
    },
  )
}

/// A row that names the caster and the area (targetFlags 5) reaches a caster its area counts
/// too by both, and the go lists it on the caster once: Spell Surge's heal over time (57340,
/// counted by flag 0x20), and Dual Shock's instant heal (52075), the caster planted in its
/// round. The client's other spells of that shape, 62599, 76561, 55186 and 66245, are in no
/// ability the server plays.
pub fn a_row_naming_caster_and_area_reaches_a_counted_caster_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let areas = spell_area.areas(tables: client_tables.shared())
  list.each([#(57_340, [136_859]), #(52_075, [122_997, 203_952])], fn(row) {
    let #(spell4_id, rows) = row
    let why = "Spell4 " <> int.to_string(spell4_id)
    let assert Ok(found_area) =
      spell_area.of_spell(areas:, spell4_id: Spell4Id(spell4_id))
      as why
    let spell =
      Spell(
        ..found_area.spell,
        spell4_base_id: Spell4BaseId(3),
        costs: [],
        requirements: [],
        caster_cast: spell_plan.NoCasterCast,
        weapon: spell_plan.NoWeaponNeeded,
        cooldown_ms: 0,
      )
    let #(_, _, effects) =
      cast_at(
        state: cast_state.new(),
        spell:,
        struck: found([me, 40]),
        at: 1000,
      )
    let on_the_caster =
      support.listed_with_delays(effects:)
      |> list.filter(fn(entry) { entry.0 == me })
      |> list.flat_map(fn(entry) { entry.1 })
      |> list.map(fn(listed) { listed.0 })
    assert on_the_caster == rows as why
  })
}

// ---- children of a channel and of a dash ----

/// `spell` without what a press of it would check, in the bag slot of base `base`.
fn unchecked(spell spell: Spell, base base: Int) -> Spell {
  Spell(
    ..spell,
    spell4_base_id: Spell4BaseId(base),
    costs: [],
    requirements: [],
    caster_cast: spell_plan.NoCasterCast,
    weapon: spell_plan.NoWeaponNeeded,
    cooldown_ms: 0,
  )
}

/// A press whose Proxy, aimed by `target`, casts `spell` as its child.
fn parent_casting(
  spell spell: Spell,
  target target: spell_plan.ProxyTarget,
) -> Spell {
  casting(
    parent: support.child(spell4_id: 250_003, base: 3),
    child: unchecked(spell:, base: 4),
    target:,
  )
}

/// A cast that runs from its press to its last timer: what is left to fire, what is asked
/// and not yet answered, and what has happened.
type Run {
  Run(
    state: State,
    waiting: List(#(Int, TimerId)),
    asked: List(cast_state.GoAsked),
    /// The gos of the spell answered, and its cast id.
    gos: Int,
    cast_id: Int,
    /// Each child started, as the go of the spell it came after and the unit it is on.
    children: List(#(Int, Int)),
    /// The heals the caster's children applied to it.
    own_heals: Int,
    now_ms: Int,
  )
}

fn absorbed(run run: Run, effects effects: List(Effect)) -> Run {
  let heals =
    list.count(effects, fn(effect) {
      case effect {
        cast_state.CasterChangeStarts(change: cast_state.Heal(..), ..) -> True
        _ -> False
      }
    })
  let waiting =
    list.fold(effects, run.waiting, fn(waiting, effect) {
      case effect {
        cast_state.StartTimer(timer:, after_ms:) -> [
          #(run.now_ms + after_ms, timer),
          ..waiting
        ]
        cast_state.CancelTimer(timer:) ->
          list.filter(waiting, fn(one) { one.1 != timer })
        _ -> waiting
      }
    })
  Run(
    ..run,
    waiting:,
    asked: list.append(run.asked, support.goes_asked(effects)),
    own_heals: run.own_heals + heals,
  )
}

/// What a run answers and does: the units inside at each go of the spell `spell4_id`, the
/// children of Spell4 `child` it records, and what happens to the cast after a go.
type Script {
  Script(
    spell4_id: Int,
    child: Int,
    /// The go of the parent, a press's own.
    parent_found: List(Int),
    inside: List(List(Int)),
    stopped_after: option.Option(
      #(Int, fn(State, Int) -> #(State, List(Effect))),
    ),
  )
}

fn ran(run run: Run, script script: Script) -> Run {
  case run.asked, list.sort(run.waiting, fn(a, b) { int.compare(a.0, b.0) }) {
    [], [] -> run
    [], [#(ms, timer), ..rest] -> {
      let #(state, effects) =
        support.fired_raw_as(caster: caster(), state: run.state, timer:, at: ms)
      ran(
        run: absorbed(
          run: Run(..run, state:, waiting: rest, now_ms: ms),
          effects:,
        ),
        script:,
      )
    }
    [asked, ..rest], _ -> {
      let Spell4Id(spell4_id) = asked.spell4_id
      let #(run, units) = case spell4_id == script.spell4_id {
        True -> #(
          Run(..run, gos: run.gos + 1, cast_id: asked.cast_id),
          list.drop(script.inside, run.gos)
            |> list.first
            |> result.unwrap([]),
        )
        False ->
          case spell4_id == script.child {
            True -> #(
              Run(..run, children: [
                #(run.gos, asked.primary_target),
                ..run.children
              ]),
              [],
            )
            False -> #(run, script.parent_found)
          }
      }
      let #(state, effects) =
        support.went(
          cast: run.state,
          caster: caster(),
          now: support.at(ms: run.now_ms),
          cast_id: asked.cast_id,
          phase: asked.phase,
          struck: found(units),
        )
      let run = absorbed(run: Run(..run, state:, asked: rest), effects:)
      let run = case script.stopped_after {
        Some(#(go, stop)) if go == run.gos && spell4_id == script.spell4_id -> {
          let #(state, effects) = stop(run.state, run.cast_id)
          absorbed(run: Run(..run, state:), effects:)
        }
        _ -> run
      }
      ran(run:, script:)
    }
  }
}

/// The press of `parent` and everything that follows it.
fn run_of(parent parent: Spell, script script: Script) -> Run {
  let plans = support.with_spells(plans: support.plans(), spells: [parent])
  let #(state, effects) =
    support.pressed_raw_in(
      plans:,
      state: cast_state.new(),
      caster: caster(),
      bag_index: bag_of(parent),
      target: 0,
      at: 1000,
    )
  let run =
    absorbed(
      run: Run(
        state:,
        waiting: [],
        asked: [],
        gos: 0,
        cast_id: 0,
        children: [],
        own_heals: 0,
        now_ms: 1000,
      ),
      effects:,
    )
  ran(run:, script:)
}

/// The children in the order of their gos, and of the units within a go.
fn children_of(run run: Run) -> List(#(Int, Int)) {
  list.sort(run.children, fn(a, b) {
    int.compare(a.0, b.0) |> order.break_tie(int.compare(a.1, b.1))
  })
}

/// Each unit of each go, as `children_of` lists them.
fn at_goes(goes goes: List(#(Int, List(Int)))) -> List(#(Int, Int)) {
  list.flat_map(goes, fn(go) { list.map(go.1, fn(unit) { #(go.0, unit) }) })
}

type Pulses {
  Pulses(
    why: String,
    /// The press is of the spell itself, so it is the caster's current cast, and not of a
    /// parent that casts it.
    pressed_itself: Bool,
    spell4_id: Int,
    child: Int,
    inside: List(List(Int)),
    stopped_after: option.Option(
      #(Int, fn(State, Int) -> #(State, List(Effect))),
    ),
    children: List(#(Int, List(Int))),
    own_heals: option.Option(Int),
  )
}

/// Warden's child 55817 (10 pulses, "every N s", client text 246578), its child 70790.
fn warden(
  why why: String,
  stopped_after stopped_after: option.Option(
    #(Int, fn(State, Int) -> #(State, List(Effect))),
  ),
  children children: List(#(Int, List(Int))),
) -> Pulses {
  let a = [40]
  let b = [40, 41]
  let c = [41]
  Pulses(
    why:,
    pressed_itself: False,
    spell4_id: 55_817,
    child: 70_790,
    inside: [a, a, a, b, b, c, c, c, c, c],
    stopped_after:,
    children:,
    own_heals: None,
  )
}

pub fn a_child_of_several_gos_starts_at_each_go_of_a_channel_and_once_in_a_dash_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each(
    [
      warden(
        "Warden: the child at each pulse on who is inside then, so on an ally that comes in between two pulses and on none that has left",
        None,
        [
          #(1, [40]),
          #(2, [40]),
          #(3, [40]),
          #(4, [40, 41]),
          #(5, [40, 41]),
          #(6, [41]),
          #(7, [41]),
          #(8, [41]),
          #(9, [41]),
          #(10, [41]),
        ],
      ),
      warden(
        "Warden: the caster dies after the third pulse, and no further child starts",
        Some(
          #(3, fn(state, _) {
            cast.died(cast: state, caster: caster(), now: support.at(ms: 4500))
          }),
        ),
        [#(1, [40]), #(2, [40]), #(3, [40])],
      ),
      Pulses(
        why: "Runic Healing: the channel is stopped after its second pulse, and no further child starts",
        pressed_itself: True,
        spell4_id: 49_580,
        child: 69_070,
        inside: [[40], [40], [40], [40]],
        stopped_after: Some(
          #(2, fn(state, _) {
            cast.stopped_by_placement(
              cast: state,
              caster: caster(),
              now: support.at(ms: 2000),
            )
          }),
        ),
        children: [#(1, [40]), #(2, [40])],
        own_heals: None,
      ),
      Pulses(
        why: "Runic Healing (\"every N s\", text 316193): the child at each of 4 pulses",
        pressed_itself: False,
        spell4_id: 49_580,
        child: 69_070,
        inside: [[40], [40], [40, 41], [41]],
        stopped_after: None,
        children: [#(1, [40]), #(2, [40]), #(3, [40, 41]), #(4, [41])],
        own_heals: None,
      ),
      Pulses(
        why: "Emission (\"every N s\", text 508644): the child at each of 3 pulses",
        pressed_itself: False,
        spell4_id: 60_119,
        child: 52_223,
        inside: [[40], [40, 41], [41]],
        stopped_after: None,
        children: [#(1, [40]), #(2, [40, 41]), #(3, [41])],
        own_heals: None,
      ),
      Pulses(
        why: "Projected Spirit (\"yourself and N allies\", text 292646; channelMaxTime 0): once on each unit in the whole dash, on the caster at the first go with nobody inside, on an ally met at two gos once, and on one met later when it is met",
        pressed_itself: False,
        spell4_id: 36_696,
        child: 37_052,
        inside: [[], [40], [me, 40, 41], [me, 41], [42]],
        stopped_after: None,
        children: [#(1, [me]), #(2, [40]), #(3, [41]), #(5, [42])],
        own_heals: Some(1),
      ),
    ],
    fn(row) {
      let spell = planned(row.spell4_id)
      let run =
        run_of(
          parent: case row.pressed_itself {
            True -> unchecked(spell:, base: 3)
            False -> parent_casting(spell:, target: spell_plan.OnCaster)
          },
          script: Script(
            spell4_id: row.spell4_id,
            child: row.child,
            parent_found: [],
            inside: row.inside,
            stopped_after: row.stopped_after,
          ),
        )
      assert children_of(run) == at_goes(row.children) as row.why
      case row.own_heals {
        Some(heals) -> {
          assert run.own_heals == heals
            as { row.why <> ": and the caster is healed once" }
        }
        None -> Nil
      }
    },
  )
}

type Aimed {
  Aimed(
    why: String,
    /// Who the parent's child is cast on: the caster, or each ally of the parent's go.
    on: spell_plan.ProxyTarget,
    parent_found: List(Int),
    inside: List(Int),
    children_on: List(Int),
  )
}

pub fn a_one_time_proxy_at_the_target_and_the_area_starts_one_child_on_each_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Projected Spirit's Proxy 77150 is aimed at the primary target and the area.
  let assert Ok(row) =
    spell4_effects.get(client_tables.shared(), Spell4EffectsId(77_150))
  assert row.target_flags == 6 as "Spell4Effects 77150 has targetFlags 6"
  let spell = planned(36_696)
  list.each(
    [
      Aimed(
        "the caster is the primary target and is not in the area: a child on it and on each ally",
        spell_plan.OnCaster,
        [],
        [40, 41],
        [me, 40, 41],
      ),
      Aimed(
        "an ally is the primary target and stands in the area too: one child on it",
        spell_plan.OnEachAlly,
        [40],
        [40, 41],
        [40, 41],
      ),
      Aimed(
        "an ally is the primary target and stands outside the area: a child on it all the same",
        spell_plan.OnEachAlly,
        [40],
        [41],
        [40, 41],
      ),
    ],
    fn(aimed) {
      let run =
        run_of(
          parent: parent_casting(spell:, target: aimed.on),
          script: Script(
            spell4_id: 36_696,
            child: 37_052,
            parent_found: aimed.parent_found,
            inside: list.repeat(aimed.inside, 5),
            stopped_after: None,
          ),
        )
      assert list.map(run.children, fn(child) { child.1 })
        |> list.sort(int.compare)
        == aimed.children_on
        as aimed.why
    },
  )
}

// ---- fields ----

type Walk {
  Walk(why: String, at_go: List(Int), places: Int, looks: List(Look))
}

pub fn a_field_gives_its_change_to_who_comes_in_and_takes_it_from_who_leaves_test() -> Nil {
  use <- owned_test.run(5000)
  let walks = [
    Walk("in, out and in again", [me], 10, [
      Look("the ally comes in", [me, 40], [40], []),
      Look("nobody moves", [me, 40], [], []),
      Look("the ally walks out", [me], [], [40]),
      Look("the ally is back", [me, 40], [40], []),
    ]),
    Walk("nobody inside at the go", [], 10, [
      Look("the field lives on, and one comes in", [40], [40], []),
    ]),
    Walk("one more than the places", [me, 40], 2, [
      Look(
        "41 comes in first in the order and 40 keeps its place",
        [me, 41, 40],
        [],
        [],
      ),
      Look("40 leaves and its place is free", [me, 41], [41], [40]),
    ]),
  ]
  list.each(walks, fn(walk) {
    let #(state, cast_id, _) =
      cast_at(
        state: cast_state.new(),
        spell: grid(),
        struck: found(walk.at_go),
        at: 1000,
      )
    walked(state:, cast_id:, places: walk.places, looks: walk.looks)
  })
  // A holder that left the caster's sight, in a spell with propertyFlags 0x100, which
  // keeps its change when the caster loses it: the next look does not find it.
  let #(state, cast_id, _) =
    cast_at(
      state: cast_state.new(),
      spell: grid(),
      struck: found([me, 40]),
      at: 1000,
    )
  let #(_, effects) =
    look(
      state:,
      cast_id:,
      caster: ally_press.esper_seeing(players: []),
      inside: [me],
      places: 10,
      at: 1500,
    )
  assert ends(effects:) == [40]
    as "the change is taken by the address it was told by"
  assert taken_off(effects:) == [40] as "and the buff with a 0x811"
}

pub fn a_later_go_of_a_field_names_the_newcomers_only_with_the_time_left_test() -> Nil {
  use <- owned_test.run(5000)
  let spell = Spell(..grid(), cooldown_ms: 5000)
  let #(state, cast_id, _) =
    cast_at(state: cast_state.new(), spell:, struck: found([me, 40]), at: 1000)
  let cooldowns = state.cooldowns
  let #(state, effects) =
    look(
      state:,
      cast_id:,
      caster: caster(),
      inside: [me, 40, 41],
      places: 10,
      at: 4000,
    )
  assert named(effects:) == [41] as "only the newcomer is named"
  let assert [ends_ms] =
    list.filter_map(effects, fn(effect) {
      case effect {
        cast_state.OtherPlayerChangeStarts(effect: held, ..) -> Ok(held.ends)
        _ -> Error(Nil)
      }
    })
    as "one change starts"
  assert ends_ms == unit_casts.EndsAt(ms: 11_000)
    as "the newcomer holds it until the field's end at 11 000, not 10 000 ms from now"
  assert state.cooldowns == cooldowns as "no cooldown starts"
  assert list.all(effects, fn(effect) {
    case effect {
      cast_state.Gain(..)
      | cast_state.Pay(..)
      | cast_state.Strike(..)
      | cast_state.CasterChangeStarts(..) -> False
      _ -> True
    }
  })
    as "and no gain, cost, go or change of the caster"
}

pub fn a_field_leaves_out_the_dead_the_unseen_and_the_other_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let areas = spell_area.areas(tables: client_tables.shared())
  let ally = player_state_support.a_player()
  let grouped = PlayerState(..ally, group_id: 1)
  // Defense Grid 54475 is for the party alone (valid targets bit 16); Energy Auger's ally
  // field 82830 is for any friendly player.
  let rows = [
    #("an ally of the party", 54_475, ally_at(2.0, grouped), [40], True),
    #(
      "dead",
      54_475,
      ally_at(2.0, PlayerState(..grouped, alive: False, health: 0)),
      [40],
      False,
    ),
    #("not in the caster's sight", 54_475, ally_at(2.0, grouped), [], False),
    #(
      "of the other faction",
      82_830,
      ally_at(2.0, PlayerState(..ally, disposition: faction_level.Hostile)),
      [40],
      False,
    ),
    #(
      "of the other faction, in the caster's party",
      82_830,
      ally_at(2.0, PlayerState(..grouped, disposition: faction_level.Hostile)),
      [40],
      True,
    ),
    #("a stranger of the same faction", 82_830, ally_at(2.0, ally), [40], True),
    #(
      "the same stranger at a party-only field",
      54_475,
      ally_at(2.0, ally),
      [40],
      False,
    ),
    #(
      "an enemy creature",
      82_830,
      strike_support.foe_at(x: 0.0, z: -2.0),
      [],
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, spell4_id, unit, sight, inside) = row
    let #(units, places) =
      strike.select_field(
        asked: cast_state.FieldAsked(
          cast_id: 5,
          spell4_id: Spell4Id(spell4_id),
          phase: 0,
          primary_target: me,
          started_at: strike_support.start_pose(),
          primary_pose: None,
        ),
        attacker: attacker(sight:, group_id: 1),
        picture: dict.from_list([#(40, unit)]),
        areas:,
        now_ms: 1000,
      )
    assert list.contains(units, 40) == inside as why
    assert list.contains(units, me) as "the caster is counted (flag 0x20)"
    assert places > 0 as "the area row's places"
  })
  // Dead and alive again between two looks: its death ends the hold, so the next look
  // gives the buff again.
  let #(state, cast_id, _) =
    cast_at(
      state: cast_state.new(),
      spell: grid(),
      struck: found([me, 40]),
      at: 1000,
    )
  let #(state, died) =
    cast.fields_let_go(cast: state, unit_id: 40, now_ms: 1200)
  assert ends(effects: died) == [40] as "its death ends the field's hold on it"
  assert taken_off(effects: died) == [40] as "with a 0x811"
  let #(_, effects) =
    look(
      state:,
      cast_id:,
      caster: caster(),
      inside: [me, 40],
      places: 10,
      at: 1500,
    )
  assert starts(effects:) == [40] as "it holds the buff after the next look"
}

/// An ally leaves the caster's sight and is back before the field's next look. A buff told while
/// the two leave each other's sight reaches nobody, so the field lets go of the ally at once and
/// the look tells it the buff again.
pub fn a_field_gives_its_change_again_to_an_ally_back_in_sight_before_the_next_look_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, cast_id, _) =
    cast_at(
      state: cast_state.new(),
      spell: grid(),
      struck: found([me, 40]),
      at: 1000,
    )
  let #(state, lost) = cast.unit_lost(cast: state, unit_id: 40, now_ms: 1200)
  assert ends(effects: lost) == [40] as "the hold ends with the sight"
  let #(_, effects) =
    look(
      state:,
      cast_id:,
      caster: caster(),
      inside: [me, 40],
      places: 10,
      at: 1500,
    )
  assert starts(effects:) == [40] as "the ally is told the buff again"
}

type End {
  End(why: String, by: fn(State, Int) -> #(State, List(Effect)))
}

pub fn every_way_a_field_ends_takes_its_change_from_each_ally_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let spell = Spell(..grid(), caster_persistence: Some(support.in_combat()))
  let fighting = cast_state.Caster(..caster(), in_combat: True)
  let ways = [
    End("its time, at 11 000", fn(state, cast_id) {
      support.fired_raw_as(
        caster: fighting,
        state:,
        timer: look_timer(state:, cast_id:),
        at: 11_000,
      )
    }),
    End("the caster's death", fn(state, _) {
      cast.died(cast: state, caster: fighting, now: support.at(ms: 3000))
    }),
    End("a stop", fn(state, cast_id) {
      cast.activation_stopped(cast: state, cast_id:)
    }),
    End("pushed off by its own recast", fn(state, _) {
      let #(state, _, effects) =
        cast_at(state:, spell: grid(), struck: found([me, 40, 41]), at: 3000)
      #(state, effects)
    }),
    End("a type 80 removal", fn(state, cast_id) {
      cast_proc.apply_removals(
        cast: state,
        removals: [lasting.NodeOff(cast_id:, unit_id: me)],
        now_ms: 3000,
      )
    }),
    End("the client's cancel of the buff", fn(state, cast_id) {
      let assert Ok(cancelled) =
        support.buff_cancelled_in(
          plans: support.with_spells(plans: support.plans(), spells: [spell]),
          state:,
          cast_id:,
          at: 3000,
        )
      cancelled
    }),
    End("a persistence that fails", fn(state, _) {
      cast.persisted(
        cast: state,
        caster: caster(),
        now: support.at(ms: 3000),
        place_of: fn(_) { Error(Nil) },
      )
    }),
    End("the caster leaves the map", fn(state, _) {
      cast_tick.left(cast: state)
    }),
  ]
  list.each(ways, fn(way) {
    let #(state, cast_id, _) =
      cast_at(
        state: cast_state.new(),
        spell:,
        struck: found([me, 40]),
        at: 1000,
      )
    let #(state, gave) =
      look(
        state:,
        cast_id:,
        caster: fighting,
        inside: [me, 40, 41],
        places: 10,
        at: 1500,
      )
    assert starts(effects: gave) == [41] as way.why
    let #(state, effects) = way.by(state, cast_id)
    let old =
      list.filter(effects, fn(effect) {
        case effect {
          cast_state.OtherPlayerChangeEnds(source:, ..) ->
            source.cast_id == cast_id && source.effect_id.value == buff
          _ -> False
        }
      })
    assert ends(effects: old) == [40, 41]
      as { way.why <> ": each ally's change ends once" }
    assert !list.any(look_timers(state:), fn(timer) {
      dict.get(state.timers, timer) == Ok(cast_state.FieldLook(cast_id:))
    })
      as { way.why <> ": and the field is not looked at again" }
  })
  // A look due in the same step as the end: the end wins, and nobody is given the buff.
  let #(state, cast_id, _) =
    cast_at(state: cast_state.new(), spell:, struck: found([me]), at: 1000)
  let #(_, effects) =
    support.fired_raw_as(
      caster: fighting,
      state:,
      timer: look_timer(state:, cast_id:),
      at: 11_000,
    )
  assert !list.any(effects, fn(effect) {
    case effect {
      cast_state.FindFieldUnits(..) | cast_state.OtherPlayerChangeStarts(..) ->
        True
      _ -> False
    }
  })
    as "a look at the field's end asks for nobody and gives nothing"
}

pub fn the_caster_holds_its_own_fields_change_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, cast_id, effects) =
    cast_at(
      state: cast_state.new(),
      spell: grid(),
      struck: found([me, 40]),
      at: 1000,
    )
  assert own(effects:) == #(1, 0) as "inside at the go: the caster has the buff"
  let at = fn(state, inside, ms) {
    look(state:, cast_id:, caster: caster(), inside:, places: 10, at: ms)
  }
  let #(state, out) = at(state, [40], 1500)
  assert own(effects: out) == #(0, 1) as "walked out: the buff ends"
  assert taken_off(effects: out) == []
    as "with no 0x811, since the marker's row holds the caster's node"
  let #(_, back) = at(state, [me, 40], 2000)
  assert own(effects: back) == #(1, 0) as "came back: the buff starts again"
  // Alone in the field, out and back: the field lives on with no holder.
  let #(state, cast_id, _) =
    cast_at(
      state: cast_state.new(),
      spell: grid(),
      struck: found([me]),
      at: 1000,
    )
  let at = fn(state, inside, ms) {
    look(state:, cast_id:, caster: caster(), inside:, places: 10, at: ms)
  }
  let #(state, out) = at(state, [], 1500)
  assert own(effects: out) == #(0, 1) as "alone, walked out"
  assert dict.has_key(state.lingering, cast_id) as "the field still lives"
  let #(_, back) = at(state, [me], 2000)
  assert own(effects: back) == #(1, 0) as "and gives the buff again"
}

/// Mind Over Body at tier 9: its field 54912 (stackPriority 900) also names the caster for
/// 1000 ms (row 181739), and its field 71011 (100, the same group) surrounds the caster. A
/// caster that has walked out of the first keeps it only as long as that row lasts.
pub fn a_caster_that_left_its_stronger_field_gets_the_weaker_one_test() -> Nil {
  use <- owned_test.run(5000)
  let brief =
    spell_plan.LastingEffect(spell_plan.Lasting(
      effect_id: Spell4EffectsId(181_739),
      phase_flags: -1,
      aim: spell_plan.AimsAtCaster,
      row: lasting.LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 1000)),
      condition: Always,
      tag: spend.always,
    ))
  let strong =
    field(spell4_id: 54_912, base: 3, group: 1549, priority: 900, kinds: [
      brief,
      area_buff(),
    ])
  let weak =
    field(spell4_id: 71_011, base: 4, group: 1549, priority: 100, kinds: [
      area_buff(),
    ])
  let #(state, first, _) =
    cast_at(
      state: cast_state.new(),
      spell: strong,
      struck: found([me]),
      at: 1000,
    )
  let #(state, second, _) = cast_at(state:, spell: weak, struck: [], at: 1000)
  let look_at = fn(state, cast_id, inside, ms) {
    look(state:, cast_id:, caster: caster(), inside:, places: 20, at: ms)
  }
  let #(state, out) = look_at(state, first, [], 1500)
  assert own(effects: out) == #(0, 1) as "the stronger field's buff ends"
  assert taken_off(effects: out) == []
    as "with no 0x811 yet, since its row 181739 still holds the caster"
  let #(state, still) = look_at(state, second, [me], 1500)
  assert own(effects: still) == #(0, 0)
    as "the weaker field passes over the caster while that row lasts"
  let assert Ok(timer) =
    list.find(dict.keys(state.timers), fn(timer) {
      dict.get(state.timers, timer) == Ok(cast_state.NodesEnd(cast_id: first))
    })
    as "the stronger field's hold on the caster is to end"
  let #(state, over) =
    support.fired_raw_as(caster: caster(), state:, timer:, at: 2000)
  assert taken_off(effects: over) == [me]
    as "the row is over 1000 ms after the go, so a 0x811 takes the icon off"
  let #(_, given) = look_at(state, second, [me], 2000)
  assert own(effects: given) == #(1, 0) as "and the weaker field gives its buff"
}

pub fn a_field_proxy_starts_its_child_on_each_ally_inside_at_each_tick_test() -> Nil {
  use <- owned_test.run(5000)
  // Field Probes' field: every 500 ms (row 92875) its child 77068 on each ally inside.
  let child =
    support.with_effects(
      spell: support.child(spell4_id: 77_068, base: 4),
      kinds: [
        spell_plan.ModifierEffect(support.armor_modifier_row(
          id: buff,
          aim: spell_plan.AimsAtPrimaryTarget,
        )),
      ],
    )
  let child =
    Spell(
      ..child,
      targeting: Targeting(
        kind: target_mechanic.Targeted,
        mechanics_flags: 41,
        valid_targets: 0,
      ),
    )
  let proxy =
    spell_plan.ProxyEffect(spell_plan.Proxy(
      effect_id: Spell4EffectsId(92_875),
      delay_ms: 0,
      phase_flags: -1,
      condition: Always,
      tag: spend.always,
      target: spell_plan.OnEachAlly,
      spell: child,
      ability: None,
      gains: [],
      period: Some(
        spell_plan.Periodic(
          schedule: ticking.Schedule(
            delay_ms: 0,
            tick_ms: 500,
            duration_ms: 4000,
            count: ticking.Ticks(8),
          ),
          persistence: None,
          at_go: [],
        ),
      ),
    ))
  let spell =
    field(spell4_id: 41_404, base: 3, group: 0, priority: 100, kinds: [
      caster_marker(),
      proxy,
    ])
  let #(state, _, effects) =
    cast_at(state: cast_state.new(), spell:, struck: found([me, 40]), at: 1000)
  let tick = fn(state, effects, ms) {
    let assert [timer, ..] =
      list.filter_map(support.started_timers(effects:), fn(started) {
        case dict.get(state_timers(state), started.0) {
          Ok(cast_state.Tick(..)) -> Ok(started.0)
          _ -> Error(Nil)
        }
      })
      as "the Proxy's next tick is due"
    let #(state, fired) =
      support.fired_raw_as(caster: caster(), state:, timer:, at: ms)
    let assert [asked] =
      list.filter_map(fired, fn(effect) {
        case effect {
          cast_state.FindProxyTickUnits(asked:) -> Ok(asked)
          _ -> Error(Nil)
        }
      })
      as "the tick asks for the units inside"
    let #(state, answered) =
      cast.proxy_tick_units_found(
        cast: state,
        caster: caster(),
        now: support.at(ms:),
        asked:,
        units: [me, 40],
        poses: dict.new(),
        indexes: dict.new(),
        first_units: dict.new(),
      )
    #(state, list.append(fired, answered))
  }
  list.fold([1500, 2000], #(state, effects), fn(so_far, ms) {
    let #(state, effects) = tick(so_far.0, so_far.1, ms)
    let #(state, effects) =
      support.answered_each(
        caster: caster(),
        state:,
        effects:,
        at: ms,
        struck_of: fn(_) { found([40]) },
        rolls: [],
        poses: dict.new(),
      )
    assert starts(effects:) == [40] as "the child lands on the ally by name"
    assert own(effects:).0 == 1 as "and on the caster"
    #(state, effects)
  })
  Nil
}

fn state_timers(state: State) -> dict.Dict(TimerId, cast_state.Due) {
  state.timers
}

pub fn two_fields_of_one_stack_give_a_unit_one_change_test() -> Nil {
  use <- owned_test.run(5000)
  // Mind Over Body's two fields, 54912 (stackPriority 900) and 71011 (100), group 1549.
  let strong =
    field(spell4_id: 54_912, base: 3, group: 1549, priority: 900, kinds: [
      area_buff(),
    ])
  let weak =
    field(spell4_id: 71_011, base: 4, group: 1549, priority: 100, kinds: [
      area_buff(),
    ])
  let at = fn(state, cast_id, ms) {
    look(state:, cast_id:, caster: caster(), inside: [40], places: 20, at: ms)
  }
  let #(state, first, _) =
    cast_at(state: cast_state.new(), spell: strong, struck: [], at: 1000)
  let #(state, second, _) = cast_at(state:, spell: weak, struck: [], at: 1000)
  let #(state, effects) = at(state, first, 1500)
  assert starts(effects:) == [40] as "the field of priority 900 gives it"
  let #(state, effects) = at(state, second, 1500)
  assert starts(effects:) == [] && ends(effects:) == []
    as "the field of priority 100 passes over the ally"
  let #(state, effects) = at(state, first, 2000)
  assert starts(effects:) == [] && ends(effects:) == []
    as "no look changes its mind while nobody moves"
  // The one that stays ends first: the next look gives the other.
  let #(state, _) = cast.activation_stopped(cast: state, cast_id: first)
  let #(_, effects) = at(state, second, 2500)
  assert starts(effects:) == [40] as "the other field gives it then"
  // A recast: the later one stays.
  let #(state, first, _) =
    cast_at(state: cast_state.new(), spell: strong, struck: [], at: 1000)
  let #(state, _) = at(state, first, 1500)
  let #(state, later, recast) =
    cast_at(state:, spell: strong, struck: found([40]), at: 1700)
  assert starts(effects: recast) == [40] && ends(effects: recast) == [40]
    as "the recast replaces the earlier cast's change"
  let #(state, effects) = at(state, later, 2200)
  assert starts(effects:) == [] && ends(effects:) == [] as "and keeps it"
  assert !dict.has_key(state.lingering, first)
    || starts(effects: at(state, first, 2200).1) == []
    as "the earlier cast, if it still lives, passes over the ally"
}

/// A linear congruential step, for a walk that is the same in every run.
fn next(seed: Int) -> Int {
  { seed * 1_103_515_245 + 12_345 } % 2_147_483_648
}

/// The units of `units` inside at this seed, in an order of its own.
fn walk_of(units: List(Int), seed: Int) -> List(Int) {
  list.filter_map(units, fn(unit) {
    let roll = next(seed * 31 + unit)
    case { roll / 65_536 } % 3 == 0 {
      True -> Error(Nil)
      False -> Ok(#(roll, unit))
    }
  })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  |> list.map(fn(entry) { entry.1 })
}

pub fn a_field_looks_at_random_moves_and_holds_exactly_who_is_inside_test() -> Nil {
  use <- owned_test.run(30_000)
  let everyone = [me, ..allies()]
  let places = 3
  list.each([1, 2, 3, 4, 5, 6, 7, 8], fn(walk) {
    let #(state, cast_id, _) =
      cast_at(state: cast_state.new(), spell: grid(), struck: [], at: 1000)
    list.fold(
      [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
      #(state, set.new()),
      fn(so_far, step) {
        let #(state, holders) = so_far
        let inside = walk_of(everyone, walk * 100 + step)
        let #(state, effects) =
          look(
            state:,
            cast_id:,
            caster: caster(),
            inside:,
            places:,
            at: 1000 + step * 500,
          )
        let #(own_starts, own_ends) = own(effects:)
        let after =
          holders
          |> set.difference(set.from_list(ends(effects:)))
          |> set.union(set.from_list(starts(effects:)))
        let after = case own_ends > 0, own_starts > 0 {
          True, _ -> set.delete(after, me)
          False, True -> set.insert(after, me)
          False, False -> after
        }
        let why =
          "walk " <> int.to_string(walk) <> ", look " <> int.to_string(step)
        assert set.to_list(after)
          |> list.all(list.contains(inside, _))
          as { why <> ": every holder is inside" }
        assert set.size(after) == int.min(places, list.length(inside))
          as { why <> ": no place is free while an ally inside has none" }
        assert set.to_list(holders)
          |> list.filter(list.contains(inside, _))
          |> list.all(set.contains(after, _))
          as { why <> ": nobody who stayed inside lost the buff" }
        #(state, after)
      },
    )
  })
}

// ---- the picture ----

/// A player of the picture `ahead` metres in front of the caster.
fn ally_at(ahead: Float, player: PlayerState) -> shown.Shown {
  shown.ShownPlayer(
    state: PlayerState(
      ..player,
      place: Some(place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: 0.0,
        y: 0.0,
        z: 0.0 -. ahead,
      )),
    ),
  )
}

fn attacker(sight sight: List(Int), group_id group_id: Int) -> strike.Attacker {
  strike.Attacker(
    ..strike_support.attacker(),
    group_id:,
    players_in_sight: dict.filter(caster().players_in_sight, fn(unit_id, _) {
      list.contains(sight, unit_id)
    }),
  )
}

/// Each go of the cast the effects write, as each unit it names with its target flags.
fn flags_of(
  effects effects: List(Effect),
  cast_id cast_id: Int,
) -> List(List(#(Int, Int))) {
  list.filter_map(support.goes_in(effects:), fn(go) {
    case go.cast_id == cast_id {
      True -> Ok(go_flags(go))
      False -> Error(Nil)
    }
  })
}

fn go_flags(go go: spell_go.SpellGo) -> List(#(Int, Int)) {
  list.map(go.targets, fn(target) { #(target.unit_id, target.flags) })
}

/// The spell with the buff's row as its one row aimed at the area.
fn marked(spell spell: Spell) -> Spell {
  Spell(..spell, area_effects: set.from_list([buff]))
}

/// Creature 10 struck by the area row, with the damage that landed.
fn blown() -> List(cast_state.Struck) {
  [
    support.hit_with(
      unit_id: 10,
      unit: support.first_life,
      descriptions: [
        hit.Description(
          spell4_effects_id: buff,
          delay_ms: 0,
          damage: SpellDamageDescription(
            raw_damage: 10,
            scaled_raw_damage: 10,
            absorbed: 0,
            shield_absorbed: 0,
            health_damage_with_overkill: 10,
            overkill: 0,
            glance: 0,
            killed: 0,
            combat_result: combat_result.Hit,
            damage_type: damage_type.Physical,
            hits: [],
          ),
        ),
      ],
      controls: [],
      ticking: [],
    ),
  ]
}

/// An ability of base 3 with the buff at the area as its one effect row.
fn area_cast() -> Spell {
  marked(
    support.with_effects(
      spell: support.child(spell4_id: 250_100, base: 3),
      kinds: [area_buff()],
    ),
  )
}

fn players_go() -> List(List(#(Int, Int))) {
  let #(_, cast_id, effects) =
    cast_at(
      state: cast_state.new(),
      spell: area_cast(),
      struck: blown(),
      at: 1000,
    )
  flags_of(effects:, cast_id:)
}

fn channel_pulses() -> List(List(#(Int, Int))) {
  let spell =
    Spell(
      ..area_cast(),
      method: spell_plan.Channeled,
      channel: Some(spell_plan.Channel(
        initial_delay_ms: 0,
        max_time_ms: 1000,
        pulse_time_ms: 500,
      )),
    )
  let scene = channel_support.channel_scene(spell:, class_id: 3, holding: 100.0)
  let run =
    channel_support.run_channel(
      channel_support.Scene(..scene, struck: blown()),
    )
  list.map(support.goes_in(effects: channel_support.effects(run:)), go_flags)
}

fn field_newcomers() -> List(List(#(Int, Int))) {
  let #(state, cast_id, _) =
    cast_at(
      state: cast_state.new(),
      spell: marked(grid()),
      struck: found([40]),
      at: 1000,
    )
  let #(_, effects) =
    look(
      state:,
      cast_id:,
      caster: caster(),
      inside: [40, 41],
      places: 10,
      at: 4000,
    )
  flags_of(effects:, cast_id:)
}

fn child_cast() -> List(List(#(Int, Int))) {
  let child = Spell(..area_cast(), spell4_base_id: Spell4BaseId(4))
  let parent =
    casting(
      parent: support.child(spell4_id: 250_003, base: 3),
      child:,
      target: spell_plan.OnCaster,
    )
  let #(state, pressed) =
    support.pressed_raw_in(
      plans: support.with_spells(plans: support.plans(), spells: [parent]),
      state: cast_state.new(),
      caster: caster(),
      bag_index: bag_of(parent),
      target: 0,
      at: 1000,
    )
  let #(_, went) =
    gone(state:, effects: pressed, spell: child, struck: blown(), at: 1000)
  list.map(support.goes_in(effects: list.append(pressed, went)), go_flags)
}

pub fn each_kind_of_go_marks_the_units_its_area_struck_test() -> Nil {
  use <- owned_test.run(10_000)
  let area = set.from_list([buff])
  let place = support.caster().place
  let creature_go = fn(struck) {
    go_flags(cast_frame.creature_went(
      cast_id: 1,
      phase: 0,
      place:,
      area_effects: area,
      struck:,
    ))
  }
  // A bot's channel pulse: its own go lists the foes with no effect, and the child cast on
  // each foe strikes it (`connection_casting.bot_strikes`), whose go is a creature's.
  let bot_pulse =
    go_flags(
      cast_frame.go_message(
        cast_id: 1,
        phase: 0,
        place:,
        area_effects: set.new(),
        struck: [],
        listed: [#(10, [])],
      ),
    )
  // A create's entry: a player who arrives late is not shown the wound animation again.
  let create =
    unit_casts.targets_of(
      view: unit_casts.CastView(
        caster_unit_id: me,
        cast_id: 1,
        spell4_id: Spell4Id(250_100),
        primary_target: 40,
        gone: True,
        current: False,
        targets: [
          unit_casts.ViewTarget(unit_id: 40, count: 1, effects: [
            unit_casts.HeldEffect(
              effect_id: Spell4EffectsId(buff),
              starts_ms: 0,
              ends: unit_casts.UntilRemoved,
            ),
          ]),
        ],
      ),
      now_ms: 1000,
    )
    |> list.map(fn(target) { #(target.unit_id, target.flags) })
  list.each(
    [
      #("a player's go", players_go(), [[#(10, 4)]]),
      #("a creature's go", [creature_go(blown())], [[#(10, 4)]]),
      #("a channel's pulses", channel_pulses(), [
        [#(10, 4)],
        [#(10, 4)],
        [#(10, 4)],
      ]),
      #("a field's newcomers", field_newcomers(), [[#(41, 4)]]),
      #("a child cast, after its parent's go", child_cast(), [[], [#(10, 4)]]),
      #("a bot's pulse and its child's go", [bot_pulse, creature_go(blown())], [
        [#(10, 0)],
        [#(10, 4)],
      ]),
      #("a cast in a unit create", [create], [[#(40, 0)]]),
    ],
    fn(row) {
      let #(name, told, expected) = row
      // The field's first go is the cast's; a newcomer's is the later one.
      let told = case name {
        "a field's newcomers" -> list.drop(told, list.length(told) - 1)
        _ -> told
      }
      assert told == expected as name
    },
  )
}
