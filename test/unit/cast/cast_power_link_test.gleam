//// Power Link and what an ally holds until the spell that holds it ends.
////
//// ```
//// press 53599 ─┬─ once ──────▶ 79790, a field without an end: a mark on each ally inside
////              └─ 250 ms ────▶ 79787, the bonus, while the unit holds the caster's mark
//// press again ──▶ 79789 takes 53599 and 79790 off the caster
//// ```
////
//// Each test runs the client's own rows through a small world: the areas the server builds
//// choose who is inside, the timers fire in time order, and the persistences are checked
//// after each input, as the connection does (`cast.persisted`). The casters stand at the
//// origin; each other player is so many metres ahead of them. 25 m is inside (the rows of
//// `Spell4AoeTargetConstraints` 358), 40 m is outside.

import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/spell4_effects
import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{type Spell, Spell}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_properties.{type Source}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/sight/held_changes
import genesis_prime/unit/sight/player_state.{PlayerState}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/strike
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/ally_press_support as ally_press
import support/client_tables
import support/fixture_tables
import support/place_support
import support/player_state_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/strike_support
import unitest

const warrior = 7

const second_warrior = 8

const ally = 40

/// A player in no group of the caster's.
const stranger = 41

const other_ally = 42

const party = 5

const press_ms = 1000

/// The rows of 79787 that give the bonus, and the Fluff of 79790 that marks an ally.
const bonus_rows = [210_445, 210_446, 210_447]

const mark_row = 210_628

/// Bag slot 11 holds base 3 and slot 20 base 4 (`cast_support.abilities`).
const first_bag = 11

const second_bag = 20

type World {
  World(
    state: State,
    me: Int,
    plans: spell_plan.Plans,
    resources_of: fn(Caster) -> Caster,
    /// How far ahead each other player in sight stands, and which are in the party.
    ahead: Dict(Int, Float),
    party: List(Int),
    waiting: List(#(Int, TimerId)),
    asked: List(cast_state.GoAsked),
    /// Whether the rounds of the gos are left open.
    holding: Bool,
    now_ms: Int,
    /// The bonus rows and the other changes each unit holds now.
    bonus: List(#(Int, Source)),
    marks: List(#(Int, Source)),
    log: List(Effect),
  )
}

fn world_of(
  me me: Int,
  spells spells: List(Spell),
  ahead ahead: List(#(Int, Float)),
) -> World {
  World(
    state: cast_state.new(),
    me:,
    plans: support.plans_of(spells),
    resources_of: fn(caster) { caster },
    ahead: dict.from_list(ahead),
    party: list.filter_map(ahead, fn(player) {
      case player.0 == stranger {
        True -> Error(Nil)
        False -> Ok(player.0)
      }
    }),
    waiting: [],
    asked: [],
    holding: False,
    now_ms: press_ms,
    bonus: [],
    marks: [],
    log: [],
  )
}

fn caster_of(world world: World) -> Caster {
  let others = dict.keys(world.ahead)
  let caster = ally_press.esper_seeing(players: others)
  world.resources_of(
    cast_state.Caster(
      ..support.caster(),
      unit_id: world.me,
      place: strike_support.attacker().place,
      other_players: players(world:),
      players_in_sight: caster.players_in_sight,
    ),
  )
}

fn attacker(world world: World) -> strike.Attacker {
  strike.Attacker(
    ..strike_support.attacker(),
    unit_id: world.me,
    group_id: party,
    players_in_sight: caster_of(world:).players_in_sight,
  )
}

fn picture(world world: World) -> shown.Picture {
  dict.map_values(players(world:), fn(_, state) { shown.ShownPlayer(state:) })
}

/// Each other player in sight, as the caster's client was told of them.
fn players(world world: World) -> Dict(Int, player_state.PlayerState) {
  dict.map_values(world.ahead, fn(unit_id, ahead) {
    PlayerState(
      ..player_state_support.a_player(),
      group_id: case list.contains(world.party, unit_id) {
        True -> party
        False -> 0
      },
      place: Some(place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: 0.0,
        y: 0.0,
        z: 0.0 -. ahead,
      )),
    )
  })
}

fn areas() -> spell_area.Areas {
  spell_area.areas(tables: fixture_tables.shared())
}

/// What the effects of one rule call change in the world.
fn absorbed(world world: World, effects effects: List(Effect)) -> World {
  list.fold(effects, world, fn(world, effect) {
    let world = World(..world, log: list.append(world.log, [effect]))
    case effect {
      cast_state.StartTimer(timer:, after_ms:) ->
        World(..world, waiting: [
          #(world.now_ms + after_ms, timer),
          ..world.waiting
        ])
      cast_state.CancelTimer(timer:) ->
        World(
          ..world,
          waiting: list.filter(world.waiting, fn(one) { one.1 != timer }),
        )
      cast_state.Strike(asked:) ->
        World(..world, asked: list.append(world.asked, [asked]))
      cast_state.FindFieldUnits(asked:) -> {
        let #(inside, places) =
          strike.select_field(
            asked:,
            attacker: attacker(world:),
            picture: picture(world:),
            areas: areas(),
            now_ms: world.now_ms,
          )
        let #(state, more) =
          cast.field_looked(
            cast: world.state,
            caster: fn() { caster_of(world:) },
            asked:,
            inside:,
            places:,
            now: support.at(ms: world.now_ms),
          )
        absorbed(world: World(..world, state:), effects: more)
      }
      cast_state.CasterChangeStarts(source:, change: cast_state.HeldChange(_)) ->
        held(world:, unit_id: world.me, source:)
      cast_state.CasterChangeEnds(source:) ->
        released(world:, unit_id: world.me, source:)
      cast_state.OtherPlayerChangeStarts(address:, source:, ..) ->
        held(world:, unit_id: address.unit_id, source:)
      cast_state.OtherPlayerChangeEnds(address:, source:) ->
        released(world:, unit_id: address.unit_id, source:)
      _ -> world
    }
  })
}

fn held(
  world world: World,
  unit_id unit_id: Int,
  source source: Source,
) -> World {
  let row = source.effect_id.value
  let entry = #(unit_id, source)
  let add = fn(entries) {
    case list.contains(entries, entry) {
      True -> entries
      False -> [entry, ..entries]
    }
  }
  case list.contains(bonus_rows, row) {
    True -> World(..world, bonus: add(world.bonus))
    False -> World(..world, marks: add(world.marks))
  }
}

fn released(
  world world: World,
  unit_id unit_id: Int,
  source source: Source,
) -> World {
  let gone = fn(entries) {
    list.filter(entries, fn(entry) { entry != #(unit_id, source) })
  }
  World(..world, bonus: gone(world.bonus), marks: gone(world.marks))
}

fn units(entries: List(#(Int, Source))) -> List(Int) {
  list.map(entries, fn(entry) { entry.0 })
  |> list.unique
  |> list.sort(int.compare)
}

/// One input of the connection: the rule call, then the persistences, then each round its
/// gos asked, each an input of its own.
fn input(
  world world: World,
  step step: fn(State, Caster) -> #(State, List(Effect)),
) -> World {
  let #(state, effects) = step(world.state, caster_of(world:))
  let world = absorbed(world: World(..world, state:), effects:)
  let #(state, effects) =
    cast.persisted(
      cast: world.state,
      caster: caster_of(world:),
      now: support.at(ms: world.now_ms),
      place_of: fn(_) { Error(Nil) },
    )
  answered(absorbed(world: World(..world, state:), effects:))
}

/// Each round the gos asked is closed by the server's own selection, unless the rounds are
/// held open.
fn answered(world world: World) -> World {
  case world.holding, world.asked {
    True, _ | False, [] -> world
    False, [asked, ..rest] -> {
      let selection =
        strike.select(
          asked:,
          attacker: attacker(world:),
          picture: picture(world:),
          areas: areas(),
          now_ms: world.now_ms,
        )
      let struck =
        list.map(selection.players, fn(player) {
          support.hit_with(
            unit_id: player.unit_id,
            unit: cast_state.HitOtherPlayer(heals: []),
            descriptions: [],
            controls: [],
            ticking: [],
          )
        })
      input(world: World(..world, asked: rest), step: fn(state, caster) {
        support.went(
          cast: state,
          caster:,
          now: support.at(ms: world.now_ms),
          cast_id: asked.cast_id,
          phase: asked.phase,
          struck:,
        )
      })
    }
  }
}

/// Every timer due by `until_ms`, earliest first.
fn advanced(world world: World, to until_ms: Int) -> World {
  let due =
    list.sort(world.waiting, fn(a, b) { int.compare(a.0, b.0) })
    |> list.filter(fn(one) { one.0 <= until_ms })
  case due {
    [] -> World(..world, now_ms: until_ms)
    [#(ms, timer), ..] -> {
      let world =
        World(
          ..world,
          now_ms: ms,
          waiting: list.filter(world.waiting, fn(one) { one.1 != timer }),
        )
      advanced(
        world: input(world:, step: fn(state, caster) {
          support.fired_raw_as(caster:, state:, timer:, at: ms)
        }),
        to: until_ms,
      )
    }
  }
}

fn pressed(world world: World, bag bag: Int) -> World {
  input(world:, step: fn(state, caster) {
    support.pressed_raw_in(
      plans: world.plans,
      state:,
      caster:,
      bag_index: bag,
      target: 0,
      at: world.now_ms,
    )
  })
}

/// Power Link's press (Spell4 53599), in the bag slot of base 3.
fn power_link() -> Spell {
  Spell(
    ..spell_tables.client_spell(spell4_id: 53_599),
    spell4_base_id: Spell4BaseId(3),
  )
}

/// A Warrior that pressed Power Link at 1000 with these players in sight, run to 1500.
fn linked(me me: Int, ahead ahead: List(#(Int, Float))) -> World {
  world_of(me:, spells: [power_link()], ahead:)
  |> pressed(bag: first_bag)
  |> advanced(to: 1500)
}

fn walked(world world: World, unit_id unit_id: Int, to ahead: Float) -> World {
  World(..world, ahead: dict.insert(world.ahead, unit_id, ahead))
}

fn after(world world: World, ms ms: Int) -> World {
  advanced(world:, to: world.now_ms + ms)
}

/// The bonus starts told among the effects written since `before`.
fn starts_since(world world: World, before before: World) -> Int {
  list.drop(world.log, list.length(before.log))
  |> list.count(fn(effect) {
    case effect {
      cast_state.CasterChangeStarts(source:, ..)
      | cast_state.OtherPlayerChangeStarts(source:, ..) ->
        list.contains(bonus_rows, source.effect_id.value)
      _ -> False
    }
  })
}

// ---- the gates of a ticking Proxy ----

pub fn a_ticking_proxys_apply_gate_is_read_at_the_go_and_its_own_gate_at_each_tick_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let gate_ids = fn(gates) {
    list.map(gates, fn(gate) { prerequisite.id(prerequisite: gate).value })
  }
  let periodic =
    list.flatten([
      dict.values(spell_plan.plans_with_later(tables:)),
      dict.values(spell_plan.tier_plans(tables:)),
    ])
    |> list.flat_map(spell_plan.tree(_, started: fn(_) { True }))
    |> list.flat_map(fn(spell) {
      spell_plan.payloads(spell:, as_kind: spell_plan.as_proxy)
    })
    |> list.filter_map(fn(proxy) {
      case proxy.period {
        Some(period) -> Ok(#(proxy.effect_id.value, #(proxy, period)))
        None -> Error(Nil)
      }
    })
    |> dict.from_list
    |> dict.to_list
  let gated =
    list.filter_map(periodic, fn(entry) {
      let #(effect_id, #(proxy, period)) = entry
      let assert Ok(row) =
        spell4_effects.get(tables:, id: Spell4EffectsId(effect_id))
        as "the Proxy's row"
      case row.prerequisite_id_caster_apply {
        0 -> Error(Nil)
        apply -> Ok(#(effect_id, apply, row.data_bits06, proxy, period))
      }
    })
  assert list.length(gated) == 25
    as "the planned ticking Proxy rows with an apply gate: Power Link's 23 and Disruptive Module's 2"
  list.each(gated, fn(row) {
    let #(effect_id, apply, own, proxy, period) = row
    let why = "Spell4Effects " <> int.to_string(effect_id)
    let at_each_tick = case proxy.condition {
      spell_plan.GatedOnCaster(gates:)
      | spell_plan.GatedOnCasterAndTarget(caster: gates, ..) -> gate_ids(gates)
      spell_plan.Always | spell_plan.GatedOnTarget(..) -> []
    }
    let own = case own {
      0 -> []
      _ -> [own]
    }
    let assert Ok(effect) =
      spell4_effects.get(tables:, id: Spell4EffectsId(effect_id))
      as why
    // Disruptive Module's 2 rows last 6 s, and its tier's text (491159) says the range is
    // asked at each tick; Power Link's 23 last until removed.
    case effect.duration_time {
      0 -> {
        assert gate_ids(period.at_go) == [apply] as why
        assert at_each_tick == own as why
      }
      _ -> {
        assert period.at_go == [] as why
        assert at_each_tick == [apply, ..own] as why
      }
    }
  })
  assert list.count(gated, fn(row) {
      list.is_empty({ row.4 }.at_go)
    })
    == 2
    as "Disruptive Module's 2 rows"
  // Rows 210449 and 210627. The press starts 79790 in its own go, so the caster is under it at
  // every tick and row 37397 (not under 79790) would fail from the first. 210627 also names
  // 43748 (not under Overdrive, 42908) in dataBits06, which is read at each tick.
  let overdrive =
    support.with_effects(
      spell: support.child(spell4_id: 42_908, base: 4),
      kinds: [
        spell_plan.LastingEffect(spell_plan.Lasting(
          effect_id: Spell4EffectsId(1),
          phase_flags: -1,
          aim: spell_plan.AimsAtCaster,
          row: lasting.LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
          condition: spell_plan.Always,
          tag: spend.always,
        )),
      ],
    )
  let bonus_casts = fn(world: World) {
    list.count(world.log, fn(effect) {
      case effect {
        cast_state.Strike(asked:) -> asked.spell4_id == Spell4Id(79_787)
        _ -> False
      }
    })
  }
  let drains = fn(world: World) {
    list.count(world.log, fn(effect) {
      case effect {
        cast_state.Gain(..) -> True
        _ -> False
      }
    })
  }
  let world =
    world_of(me: warrior, spells: [power_link(), overdrive], ahead: [])
    |> pressed(bag: first_bag)
    |> advanced(to: 2000)
  assert bonus_casts(world) == 4 as "79787 is cast at each of the four ticks"
  assert drains(world) == 4 as "and 79788 drains at each"
  let world = pressed(world:, bag: second_bag) |> advanced(to: 3000)
  assert bonus_casts(world) == 8
    as "under Overdrive the bonus goes on: its row holds no gate of its own"
  assert drains(world) == 4 as "and the drain stops: 43748 is read at each tick"
}

/// Disruptive Module's tier 9 (Spell4 56119), pressed with `at_go` Volatility, which is
/// `later` from before its first tick: how often it cast its normal shield heal (56127) and
/// the larger one (56137) over its 6 s.
fn heals_across_volatility(
  at_go at_go: Float,
  later later: Float,
) -> #(Int, Int) {
  let tables = client_tables.shared()
  let assert Ok(spell) =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id: 56_119,
      chain: [],
    )
    as "Disruptive Module's tier 9"
  let with_volatility = fn(value) {
    fn(caster) {
      cast_state.Caster(
        ..caster,
        resources: support.holding(class_id: 2, value:),
      )
    }
  }
  let world =
    World(
      ..world_of(
        me: warrior,
        spells: [Spell(..spell, spell4_base_id: Spell4BaseId(3))],
        ahead: [],
      ),
      resources_of: with_volatility(at_go),
    )
    |> pressed(bag: first_bag)
    |> advanced(to: press_ms + spell.cast_time_ms)
  let world =
    World(..world, resources_of: with_volatility(later))
    |> after(ms: 7000)
  let casts = fn(spell4_id) {
    list.count(world.log, fn(effect) {
      case effect {
        cast_state.Strike(asked:) -> asked.spell4_id == Spell4Id(spell4_id)
        _ -> False
      }
    })
  }
  #(casts(56_127), casts(56_137))
}

pub fn a_timed_proxys_apply_gate_is_read_at_each_tick_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Text 491159: "While between 30 and 70 Volatility, restore ... each tick". Rows 133949
  // (the normal heal, outside the range) and 133970 (the larger one, inside).
  assert heals_across_volatility(at_go: 25.0, later: 50.0) == #(0, 6)
    as "into the range before the first tick: the larger heal at each"
  assert heals_across_volatility(at_go: 65.0, later: 80.0) == #(6, 0)
    as "out of the range before the first tick: the normal heal at each"
}

// ---- an unchanged bonus ----

pub fn no_spell_held_under_a_cast_has_a_factored_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let held =
    list.flatten([
      dict.values(spell_plan.plans_with_later(tables:)),
      dict.values(spell_plan.tier_plans(tables:)),
    ])
    |> list.flat_map(spell_plan.tree(_, started: fn(_) { True }))
    |> list.filter(fn(spell) { option.is_some(spell.holder_persistence) })
  assert held != [] as "Power Link's bonus spells"
  // A unit that holds such a spell's changes is given nothing by a later go of it, which is
  // right while every go gives the same amounts.
  assert list.all(held, fn(spell) {
    spell_plan.payloads(spell:, as_kind: spell_plan.as_modifier)
    |> list.all(fn(row) { option.is_none(row.factor) })
  })
}

/// What the casts told other players among the effects written since `before`: change
/// starts, change ends and "the cast went", each as the player told.
fn tells_since(
  world world: World,
  before before: World,
) -> #(List(Int), List(Int), List(Int)) {
  let since = list.drop(world.log, list.length(before.log))
  let starts =
    list.filter_map(since, fn(effect) {
      case effect {
        cast_state.OtherPlayerChangeStarts(address:, ..) -> Ok(address.unit_id)
        _ -> Error(Nil)
      }
    })
  let ends =
    list.filter_map(since, fn(effect) {
      case effect {
        cast_state.OtherPlayerChangeEnds(address:, ..) -> Ok(address.unit_id)
        _ -> Error(Nil)
      }
    })
  let went =
    list.filter_map(since, fn(effect) {
      case effect {
        cast_state.OtherPlayerCastWent(address:, ..) -> Ok(address.unit_id)
        _ -> Error(Nil)
      }
    })
  #(starts, ends, went)
}

pub fn an_unchanged_bonus_is_told_to_an_ally_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let world = linked(me: warrior, ahead: [#(ally, 5.0), #(other_ally, 6.0)])
  let steady = after(world:, ms: 2000)
  assert tells_since(world: steady, before: world) == #([], [], [])
    as "eight ticks in which nothing changes tell no ally anything"
  assert units(steady.bonus) == [warrior, ally, other_ally]

  let out = walked(world: steady, unit_id: ally, to: 40.0) |> after(ms: 1000)
  assert tells_since(world: out, before: steady)
    == #([], [ally, ally, ally, ally], [])
    as "who leaves is told the ends of the 3 bonus rows and of the mark, alone"

  let back = walked(world: out, unit_id: ally, to: 5.0) |> after(ms: 1000)
  let #(starts, ends, went) = tells_since(world: back, before: out)
  assert starts == [ally, ally, ally, ally]
    as "who joins is told the mark and the 3 rows once, alone"
  assert ends == []
  assert list.all(went, fn(unit_id) { unit_id == ally })
  assert units(back.bonus) == [warrior, ally, other_ally]

  // The casts that still hold an ally end with the switch, as one cast would.
  let off = pressed(world: back, bag: first_bag)
  assert units(off.bonus) == []
  assert units(off.marks) == []
}

// ---- the bonus ----

pub fn power_link_gives_its_bonus_to_the_party_inside_and_takes_it_from_who_leaves_test() -> Nil {
  use <- owned_test.run(60_000)
  let both = [#(ally, 5.0), #(stranger, 5.0)]
  let world = linked(me: warrior, ahead: both)
  assert units(world.bonus) == [warrior, ally]
    as "the Warrior and the party member inside have the bonus, the stranger none"
  assert units(world.marks) == [ally] as "79790 marks the party member"
  assert list.map(world.marks, fn(mark) { { mark.1 }.effect_id.value })
    == [mark_row]
    as "with its Fluff row, which changes nothing"
  let world = walked(world:, unit_id: ally, to: 40.0) |> after(ms: 1000)
  assert units(world.bonus) == [warrior] as "walked out: the bonus is gone"
  assert units(world.marks) == [] as "and the mark"
  let world = walked(world:, unit_id: ally, to: 5.0) |> after(ms: 1000)
  assert units(world.bonus) == [warrior, ally] as "back inside: given again"
  let world = World(..world, party: []) |> after(ms: 1000)
  assert units(world.bonus) == [warrior]
    as "left the party while inside: the next look takes the bonus"
  let world = World(..world, party: [ally]) |> after(ms: 1000)
  assert units(world.bonus) == [warrior, ally] as "joined again"

  // The press that switches it off.
  let off = pressed(world:, bag: first_bag)
  assert units(off.bonus) == []
    as "79789 takes 79790 off, so 37409 fails on all"
  assert units(off.marks) == []
  let later = after(world: off, ms: 2000)
  assert starts_since(world: later, before: off) == 0
    as "and no bonus starts again"

  // The press off while a tick's go is out: the tick's go lands after the press off has gone
  // and gives nothing.
  let out = World(..world, holding: True) |> after(ms: 250)
  assert out.asked != [] as "a go of 79787 waits for its round"
  let off = pressed(world: out, bag: first_bag)
  let #(ticks, press) =
    list.partition(off.asked, fn(asked) { asked.spell4_id == Spell4Id(79_787) })
  let pressed_off = answered(World(..off, holding: False, asked: press))
  assert units(pressed_off.marks) == [] as "79789 has gone"
  let landed = answered(World(..pressed_off, asked: ticks)) |> after(ms: 1000)
  assert units(landed.bonus) == []
  assert starts_since(world: landed, before: off) == 0
    as "no bonus starts after the press off"

  // Kinetic Energy running low: the proc 210455 on the Warrior casts 79789.
  let low =
    World(..world, resources_of: fn(caster) {
      cast_state.Caster(
        ..caster,
        resources: support.holding(class_id: 1, value: 200.0),
      )
    })
    |> input(step: fn(state, caster) {
      cast.raised(cast: state, facts: [
        cast_state.ResourceMoved(slot: 1, from: 260.0, to: 200.0, fired: False),
      ])
      |> fn(state) { #(state, []) }
      |> support.then_procs(caster:, at: world.now_ms)
    })
  assert units(low.bonus) == [] as "Kinetic Energy below 25% switches it off"
  assert units(low.marks) == []

  // The Warrior dies.
  let dead =
    input(world:, step: fn(state, caster) {
      cast.died(cast: state, caster:, now: support.at(ms: world.now_ms))
    })
  assert units(dead.bonus) == [] as "the death ends every bonus"
  assert units(dead.marks) == []

  // The Warrior leaves the map or disconnects.
  let gone = input(world:, step: fn(state, _) { cast_tick.left(cast: state) })
  let allies = fn(entries) {
    list.filter(units(entries), fn(unit_id) { unit_id != warrior })
  }
  assert allies(gone.bonus) == [] as "leaving ends every ally's bonus"
  assert allies(gone.marks) == []

  // An ally dies or leaves: its own bonus ends, the others keep theirs.
  let two = linked(me: warrior, ahead: [#(ally, 5.0), #(other_ally, 6.0)])
  assert units(two.bonus) == [warrior, ally, other_ally]
  list.each(
    [
      #("dies", fn(state, now_ms) {
        cast.fields_let_go(cast: state, unit_id: ally, now_ms:)
      }),
      #("leaves sight", fn(state, now_ms) {
        cast.unit_lost(cast: state, unit_id: ally, now_ms:)
      }),
    ],
    fn(way) {
      let lost =
        World(..two, ahead: dict.delete(two.ahead, ally))
        |> input(step: fn(state, _) { way.1(state, two.now_ms) })
        |> after(ms: 1000)
      assert units(lost.bonus) == [warrior, other_ally]
        as { "an ally that " <> way.0 <> " loses its own bonus alone" }
      assert units(lost.marks) == [other_ally] as way.0
    },
  )
}

// ---- an aura removed from its caster ----

pub fn an_aura_removed_from_its_caster_ends_on_every_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  let world = linked(me: warrior, ahead: [#(ally, 5.0), #(other_ally, 6.0)])
  assert units(world.marks) == [ally, other_ally]
    as "79790 marks each ally inside"
  let assert [#(_, source), ..] = world.marks as "a mark"
  // The type 80 row 210457 aims at the Warrior alone.
  let before = world
  let removed =
    input(world:, step: fn(state, _) {
      cast_proc.apply_removals(
        cast: state,
        removals: [lasting.NodeOff(cast_id: source.cast_id, unit_id: warrior)],
        now_ms: world.now_ms,
      )
    })
  assert units(removed.marks) == [] as "the allies' marks end with the caster's"
  let taken_off =
    list.drop(removed.log, list.length(before.log))
    |> support.writes
    |> support.removed_targets
    |> list.filter(fn(removed) { removed.0 == source.cast_id })
    |> list.flat_map(fn(removed) { removed.1 })
    |> list.sort(int.compare)
  assert taken_off == [warrior, ally, other_ally]
    as "opcode.0x811: the cast is taken off every unit"
  let later = after(world: removed, ms: 1000)
  assert units(later.marks) == [] as "and it is not looked at again"
}

// ---- what an ally holds until removed ----

/// Recursive Matrix (Spell4 42572 of base 26762): a Fluff on the primary target that lasts
/// until removed, in an aura of 10000 ms. It is cast here on the ally by the Proxy of a press
/// at that ally, since a press of a method 10 spell that is no field is refused.
fn matrix_on_the_ally() -> Spell {
  let matrix = spell_tables.client_spell(spell4_id: 42_572)
  let child =
    Spell(
      ..matrix,
      spell4_base_id: Spell4BaseId(4),
      costs: [],
      requirements: [],
      caster_cast: spell_plan.NoCasterCast,
      weapon: spell_plan.NoWeaponNeeded,
      cooldown_ms: 0,
    )
  support.with_effects(
    spell: Spell(
      ..support.child(spell4_id: 250_003, base: 3),
      // Phantasmal Armor's mechanics: a press that names an ally.
      targeting: spell_tables.client_spell(spell4_id: 32_820).targeting,
      target_aim: spell_tables.client_spell(spell4_id: 32_820).target_aim,
    ),
    kinds: [
      spell_plan.ProxyEffect(spell_plan.Proxy(
        effect_id: Spell4EffectsId(90_010),
        delay_ms: 0,
        phase_flags: -1,
        condition: spell_plan.Always,
        tag: spend.always,
        target: spell_plan.OnPrimaryTarget,
        spell: child,
        ability: None,
        gains: [],
        period: None,
      )),
    ],
  )
}

const matrix_fluff = 175_083

/// The Esper's Mind Over Body tier 9 (Spell4 54904), pressed at an ally: its Proxy starts the
/// field 54912 on that ally, whose Fluff row 175013 lasts until removed for 6000 ms.
fn mind_over_body() -> Spell {
  Spell(
    ..spell_tables.client_spell(spell4_id: 54_904),
    spell4_base_id: Spell4BaseId(3),
    costs: [],
    requirements: [],
    weapon: spell_plan.NoWeaponNeeded,
    cooldown_ms: 0,
  )
}

const mind_over_body_fluff = 175_013

/// The units told an end of the row, among the effects written since `before`.
fn ended_on(
  world world: World,
  before before: World,
  row row: Int,
) -> List(Int) {
  list.drop(world.log, list.length(before.log))
  |> list.filter_map(fn(effect) {
    case effect {
      cast_state.OtherPlayerChangeEnds(address:, source:)
        if source.effect_id.value == row
      -> Ok(address.unit_id)
      _ -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
}

pub fn a_change_an_ally_holds_until_removed_ends_with_the_spell_that_holds_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Fluff of base 26762, on a pressed ally.
  let at_start =
    world_of(me: warrior, spells: [matrix_on_the_ally()], ahead: [#(ally, 5.0)])
  let world =
    input(world: at_start, step: fn(state, caster) {
      ally_press.pressed_at_in(
        plans: at_start.plans,
        bag: first_bag,
        target: ally,
        state:,
        caster:,
        at: press_ms,
      )
    })
  let assert [#(change, sight, spell4_id, effect, source)] =
    list.filter_map(world.log, fn(told) {
      case told {
        cast_state.OtherPlayerChangeStarts(
          source:,
          change:,
          sight:,
          spell4_id:,
          effect:,
          ..,
        )
          if source.effect_id.value == matrix_fluff
        -> Ok(#(change, sight, spell4_id, effect, source))
        _ -> Error(Nil)
      }
    })
    as "the ally is told the Fluff it holds"
  assert change == player_change.Shows as "which changes nothing it has"
  // Told as any row that lasts until removed in an aura is (Energy Auger's 217926): the
  // server's own timer ends it with the aura, which the end below reads.
  assert effect.ends == unit_casts.UntilRemoved as "told until removed"
  let #(ledger, _) =
    held_changes.started(
      held: held_changes.new(),
      by: map_support.address(number: 1),
      unit_id: warrior,
      source:,
      sight:,
      spell4_id:,
      effect:,
      trigger: held_changes.trigger_of(told: change),
    )
  assert list.map(
      held_changes.cast_views(
        held: ledger,
        holder_unit_id: ally,
        now_ms: press_ms,
      ),
      fn(view) { view.spell4_id },
    )
    == [Spell4Id(42_572)]
    as "a viewer that arrives is listed the buff by the ally's create"
  let ended = advanced(world:, to: press_ms + 10_000)
  assert ended_on(world: ended, before: world, row: matrix_fluff) == [ally]
    as "the aura's end ends it on the ally"
  let gone = input(world:, step: fn(state, _) { cast_tick.left(cast: state) })
  assert ended_on(world: gone, before: world, row: matrix_fluff) == [ally]
    as "and so does the caster's leaving"

  // Mind Over Body tier 9, a real press at an ally.
  let at_start =
    world_of(me: warrior, spells: [mind_over_body()], ahead: [#(ally, 5.0)])
  let shown =
    input(world: at_start, step: fn(state, caster) {
      ally_press.pressed_at_in(
        plans: at_start.plans,
        bag: first_bag,
        target: ally,
        state:,
        caster:,
        at: press_ms,
      )
    })
    // Past the press's cast time, 1250 ms.
    |> advanced(to: press_ms + 1500)
  let assert [#(change, ends, spell4_id)] =
    list.filter_map(shown.log, fn(told) {
      case told {
        cast_state.OtherPlayerChangeStarts(
          source:,
          change:,
          spell4_id:,
          effect:,
          ..,
        )
          if source.effect_id.value == mind_over_body_fluff
        -> Ok(#(change, effect.ends, spell4_id))
        _ -> Error(Nil)
      }
    })
    as "the ally is told Mind Over Body's buff"
  assert change == player_change.Shows && ends == unit_casts.UntilRemoved
    as "a buff that changes nothing it has"
  assert spell4_id == Spell4Id(54_912)
  let still = advanced(world: shown, to: press_ms + 6000)
  assert ended_on(world: still, before: shown, row: mind_over_body_fluff) == []
    as "shown for its 6000 ms"
  let over = advanced(world: shown, to: press_ms + 8000)
  assert ended_on(world: over, before: shown, row: mind_over_body_fluff)
    == [ally]
    as "and then ended on the ally"
  let dead =
    input(world: shown, step: fn(state, _) {
      cast.fields_let_go(cast: state, unit_id: ally, now_ms: shown.now_ms)
    })
  assert ended_on(world: dead, before: shown, row: mind_over_body_fluff)
    == [ally]
    as "the ally's death ends it"
  let gone =
    input(world: shown, step: fn(state, _) { cast_tick.left(cast: state) })
  assert ended_on(world: gone, before: shown, row: mind_over_body_fluff)
    == [ally]
    as "the caster leaves"
}

// ---- two Warriors ----

/// The cast ids an ally's ledger holds after what the Warrior's effects told it.
fn told(
  held held: held_changes.Held,
  number number: Int,
  unit_id unit_id: Int,
  effects effects: List(Effect),
) -> held_changes.Held {
  list.fold(effects, held, fn(held, effect) {
    case effect {
      cast_state.OtherPlayerChangeStarts(
        address:,
        source:,
        change:,
        sight:,
        spell4_id:,
        effect:,
      )
        if address.unit_id == ally
      ->
        held_changes.started(
          held:,
          by: map_support.address(number:),
          unit_id:,
          source:,
          sight:,
          spell4_id:,
          effect:,
          trigger: held_changes.trigger_of(told: change),
        ).0
      cast_state.OtherPlayerChangeEnds(address:, source:)
        if address.unit_id == ally
      ->
        case held_changes.released(held:, source:) {
          Ok(#(held, _)) -> held
          Error(Nil) -> held
        }
      _ -> held
    }
  })
}

pub fn two_warriors_power_links_each_end_with_their_own_warrior_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = linked(me: warrior, ahead: [#(ally, 5.0)])
  let second = linked(me: second_warrior, ahead: [#(ally, 5.0)])
  // Whose casts the ally holds, by the caster each cast id names.
  let casters = fn(first: World, second: World) {
    held_changes.new()
    |> told(number: 1, unit_id: warrior, effects: first.log)
    |> told(number: 2, unit_id: second_warrior, effects: second.log)
    |> held_changes.cast_views(holder_unit_id: ally, now_ms: 1500)
    |> list.map(fn(view) { cast_state.caster_of(view.cast_id) })
    |> list.unique
    |> list.sort(int.compare)
  }
  assert casters(first, second) == [warrior, second_warrior]
    as "the ally holds both"
  // The press that switches it off waits out the cooldown of the first.
  let off = after(world: first, ms: 500) |> pressed(bag: first_bag)
  assert units(off.bonus) == []
  assert casters(off, second) == [second_warrior]
    as "the first Warrior's end leaves the second's"
  let apart = walked(world: second, unit_id: ally, to: 40.0) |> after(ms: 1000)
  assert casters(first, apart) == [warrior]
    as "walking out of the second's area leaves the first's"
}
