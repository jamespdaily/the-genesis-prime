//// The cast rule (`genesis_prime/unit/cast/cast`) for a child spell a Proxy, a tick or a
//// proc truly starts on the caster: the caster is that child's target, so the child's rows
//// aimed at the primary target (`Spell4Effects.targetFlags` 2) change the caster. A child
//// that only borrows the caster as a stand-in for a unit the server does not name changes
//// nobody. Expected values come from these places:
//// - `Spell4Effects.targetFlags.child_on_caster`: the tooltips that give the caster these
////   very rows.
//// - The client's rows, kept in the fixture (`table_rows -- Spell4Effects <ids>`):
////   property, mode, multiplier and durationTime of each row the tests name.

import connection/intent_support
import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{Spell4EffectsId, UnitProperty2Id}
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan.{type ProcRow, type Spell, Spell}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/sight/player_address
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import shared/spell/cast_shortcut_test as quest_button
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/player_state_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unitest

const press_ms = 1000

/// Past every duration the tests' rows hold.
const until_ms = 30_000

/// The classes, as `Class` numbers them.
const engineer = 2

const esper = 3

const medic = 4

const stalker = 5

const spellslinger = 7

/// A caster of the class with its resource filled, full Focus and 1 health short, so no
/// press is refused for what it costs.
fn caster_of(class_id class_id: Int, points points: Float) -> Caster {
  support.hurt(
    caster: support.caster_holding(resources: support.holding(
      class_id:,
      value: points,
    )),
  )
}

/// Every effect of the client's spell pressed at oneself by `caster`, driven past each
/// duration: the step's time and its effects, the press first.
fn pressed(
  spell4_id spell4_id: Int,
  caster caster: Caster,
) -> List(#(Int, List(Effect))) {
  let #(effects, steps) =
    support.pressed_and_run(
      spell: spell_tables.client_spell(spell4_id:),
      caster:,
      press_ms:,
      until_ms:,
    )
  [#(press_ms, effects), ..steps]
}

/// One property change the caster is given: when, by which row, and what it does.
type Given {
  Given(at: Int, row: Int, change: unit_properties.Modifier)
}

/// The property changes the steps start on the caster, in the rows' order.
fn given(steps steps: List(#(Int, List(Effect)))) -> List(Given) {
  list.flat_map(steps, fn(step) {
    list.map(support.property_starts(effects: step.1), fn(start) {
      Given(at: step.0, row: { start.0 }.effect_id.value, change: start.1)
    })
  })
}

/// The time each change of these rows ends on the caster.
fn ended(
  steps steps: List(#(Int, List(Effect))),
  rows rows: List(Int),
) -> List(#(Int, Int)) {
  list.flat_map(steps, fn(step) {
    list.filter_map(support.caster_change_ends(effects: step.1), fn(source) {
      case list.contains(rows, source.effect_id.value) {
        True -> Ok(#(step.0, source.effect_id.value))
        False -> Error(Nil)
      }
    })
  })
}

/// A row's change of one property: `multiplier` is its dataBits02 column, a float's bits.
fn change(
  property property: Int,
  mode mode: Int,
  multiplier multiplier: Int,
) -> unit_properties.Modifier {
  let assert Ok(multiplier) = float32.of_column(multiplier)
    as "dataBits02 of the row is a finite float"
  unit_properties.Change(
    property: UnitProperty2Id(property),
    mode:,
    multiplier:,
    flat: 0.0,
    per_level: 0.0,
  )
}

/// One ability whose child on the caster holds property rows aimed at the primary target:
/// the time of the go that starts the child, after the press (the castTime of Spell4 54836,
/// the phaseDelay of SpellPhase 8549 of 48033), each row's id, property, mode and
/// multiplier, and the rows' one durationTime.
type SelfChild {
  SelfChild(
    name: String,
    spell4_id: Int,
    caster: Caster,
    go_after_ms: Int,
    rows: List(#(Int, Int, Int, Int)),
    duration_ms: Int,
  )
}

pub fn a_child_started_on_its_caster_changes_it_by_its_rows_aimed_at_the_primary_target_test() -> Nil {
  use <- owned_test.run(60_000)
  // Texts 451641 (Decimate, row 113225), 363752 (Empowering Probes, 93343 and 219532),
  // 491697 (Ricochet, 204776) and 419979 (Personal Defense Unit, 102711). The other rows of
  // each child are aimed and timed as the named one is.
  let abilities = [
    SelfChild(
      name: "Decimate",
      spell4_id: 48_033,
      caster: caster_of(class_id: stalker, points: 100.0),
      go_after_ms: 250,
      rows: [
        #(113_225, 159, 3, 1_063_675_494),
        #(113_226, 160, 3, 1_063_675_494),
        #(179_998, 161, 3, 1_063_675_494),
      ],
      duration_ms: 10_000,
    ),
    SelfChild(
      name: "Empowering Probes",
      spell4_id: 41_533,
      caster: caster_of(class_id: medic, points: 4.0),
      go_after_ms: 0,
      rows: [
        #(93_343, 138, 3, 1_065_772_646),
        #(104_257, 139, 3, 1_065_772_646),
        #(104_258, 140, 3, 1_065_772_646),
        #(219_532, 162, 3, 1_065_772_646),
      ],
      duration_ms: 10_000,
    ),
    SelfChild(
      name: "Ricochet tier 9",
      spell4_id: 54_836,
      caster: caster_of(class_id: spellslinger, points: 100.0),
      go_after_ms: 1250,
      rows: [
        #(204_774, 159, 1, 1_063_675_494),
        #(204_775, 160, 1, 1_063_675_494),
        #(204_776, 161, 1, 1_063_675_494),
      ],
      duration_ms: 5000,
    ),
    SelfChild(
      name: "Personal Defense Unit",
      spell4_id: 44_471,
      caster: caster_of(class_id: engineer, points: 100.0),
      go_after_ms: 0,
      rows: [
        #(102_711, 160, 1, 1_060_991_140),
        #(102_712, 159, 1, 1_060_991_140),
        #(179_326, 161, 1, 1_060_991_140),
      ],
      duration_ms: 5000,
    ),
  ]
  list.each(abilities, fn(ability) {
    let steps = pressed(spell4_id: ability.spell4_id, caster: ability.caster)
    assert given(steps:)
      == list.map(ability.rows, fn(row) {
        Given(
          at: press_ms + ability.go_after_ms,
          row: row.0,
          change: change(property: row.1, mode: row.2, multiplier: row.3),
        )
      })
      as { ability.name <> ": each row changes the caster once, at the go" }
    assert ended(steps:, rows: list.map(ability.rows, fn(row) { row.0 }))
      == list.map(ability.rows, fn(row) {
        #(press_ms + ability.go_after_ms + ability.duration_ms, row.0)
      })
      as { ability.name <> ": each change ends with its row's durationTime" }
  })
}

pub fn a_tick_of_a_proxy_at_its_caster_names_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  // Text 245408: Mental Boon restores health and grants a Nimble to yourself every 0.5 s. Its
  // Proxies tick every 500 ms for 6000 ms; with 3 Psi Points the tick's child gives the
  // Nimble of row 84800's value, property 39 (Dash Regeneration) by 1067030938 or the 3
  // point row's own column, for 550 ms.
  list.each([55_925, 55_926, 55_927, 55_928, 55_929], fn(tier) {
    let steps =
      pressed(spell4_id: tier, caster: caster_of(class_id: esper, points: 3.0))
    let nimbles =
      list.filter(given(steps:), fn(one) {
        case one.change {
          unit_properties.Change(property:, ..) ->
            property == UnitProperty2Id(39)
          unit_properties.Conversion(..) -> False
        }
      })
    assert list.map(nimbles, fn(one) { one.at })
      == list.index_map(list.repeat(Nil, 12), fn(_, index) {
        press_ms + 500 * { index + 1 }
      })
      as "one Nimble at each of the twelve ticks"
    let assert Ok(last) = list.last(nimbles) as "the last tick gives one"
    assert list.last(ended(steps:, rows: [last.row]))
      == Ok(#(last.at + 550, last.row))
      as "the last Nimble ends with its row's durationTime"
  })

  // Each tick of a planted Proxy that starts Decimate's child itself, aimed at the caster and
  // at the primary target, which a press at oneself makes the caster.
  let child = spell_tables.client_spell(spell4_id: decimate_child)
  list.each([spell_plan.OnCaster, spell_plan.OnPrimaryTarget], fn(target) {
    let #(effects, steps) =
      support.pressed_and_run(
        spell: starting(child:, target:, period: every_half_second()),
        caster: support.caster(),
        press_ms:,
        until_ms: press_ms + 1000,
      )
    assert list.map(given(steps: [#(press_ms, effects), ..steps]), fn(one) {
        #(one.at, one.row)
      })
      == list.flat_map([press_ms + 500, press_ms + 1000], fn(at) {
        list.map(decimate_child_rows, fn(row) { #(at, row) })
      })
      as "the child of each tick changes the caster"
  })
}

/// A Proxy's tick every 500 ms from its go, with no end of its own.
fn every_half_second() -> option.Option(spell_plan.Periodic) {
  Some(spell_plan.Periodic(
    persistence: None,
    at_go: [],
    schedule: support.open_schedule(delay_ms: 0, tick_ms: 500),
  ))
}

/// A planted spell whose one Proxy starts `child` on `target`.
fn starting(
  child child: Spell,
  target target: spell_plan.ProxyTarget,
  period period: option.Option(spell_plan.Periodic),
) -> Spell {
  spell_plan.with_proxies(
    spell: support.child(spell4_id: 250_201, base: 250_201),
    proxies: [
      spell_plan.Proxy(
        ability: None,
        period:,
        effect_id: Spell4EffectsId(90_002),
        delay_ms: 0,
        phase_flags: -1,
        condition: spell_plan.Always,
        tag: spend.always,
        target:,
        spell: child,
        gains: [],
      ),
    ],
  )
}

/// Bolster's child 82438 gives this row, property 42 by 1066192077 for 7000 ms, to a caster
/// that holds the rune set spell 82431 (its caster apply Prerequisite 38543, type 50;
/// `table_rows -- Spell4Effects 216950`).
const bolster_row = 216_950

const bolster = 32_821

const rune_set = 82_431

/// The planted base of the rune set's standing spell.
const rune_set_base = 1

/// Bolster as the planted base 3 and the rune set the caster holds, with the state after the
/// rune set was started.
fn holding_the_rune_set(caster caster: Caster) -> #(spell_plan.Plans, State) {
  let plans =
    support.plans_of([
      Spell(
        ..spell_tables.client_spell(spell4_id: bolster),
        spell4_base_id: id.Spell4BaseId(3),
      ),
      Spell(
        ..spell_tables.client_spell(spell4_id: rune_set),
        spell4_base_id: id.Spell4BaseId(rune_set_base),
      ),
    ])
  let #(state, effects) =
    support.standing_started(
      cast: cast_state.new(),
      caster:,
      plans:,
      base: id.Spell4BaseId(rune_set_base),
      now: support.at(ms: 500),
    )
  let #(state, _) =
    support.answered_as(
      caster:,
      state:,
      effects:,
      at: 500,
      struck: [],
      rolls: [],
    )
  #(plans, state)
}

pub fn a_child_of_a_press_at_oneself_lands_its_target_rows_on_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 32821 (Bolster): Proxy 216947, aimed at the primary target, starts 82438.
  let caster = caster_of(class_id: esper, points: 0.0)
  let #(plans, state) = holding_the_rune_set(caster:)
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: support.started_bag_index,
      target: caster.unit_id,
      at: press_ms,
    )
  let #(state, answered) =
    support.answered_as(
      caster:,
      state:,
      effects: raw,
      at: press_ms,
      struck: [],
      rolls: [],
    )
  let effects = list.append(raw, answered)
  assert support.refusal_results(effects:) == []
    as "the press at oneself is taken"
  let #(_, later) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects:,
      from_ms: press_ms,
      until_ms:,
    )
  let steps = [#(press_ms, effects), ..later]
  assert given(steps:)
    == [
      Given(
        at: press_ms,
        row: bolster_row,
        change: change(property: 42, mode: 1, multiplier: 1_066_192_077),
      ),
    ]
    as "the press at oneself makes the caster the child's target"
  assert ended(steps:, rows: [bolster_row]) == [#(press_ms + 7000, bolster_row)]
    as "the change ends with its durationTime"

  let #(plans, state) = holding_the_rune_set(caster:)
  let effects = pressed_at_a_player(plans:, state:, caster:)
  assert support.property_starts(effects:) == []
    as "pressed at an ally it changes the caster by nothing"
  assert told_rows(effects:) |> list.filter(fn(row) { row.1 == bolster_row })
    == [#(ally, bolster_row)]
    as "and the ally alone, once"
}

const ally = 40

/// Every effect of Bolster pressed at the player `ally`, whom the caster sees.
fn pressed_at_a_player(
  plans plans: spell_plan.Plans,
  state state: State,
  caster caster: Caster,
) -> List(Effect) {
  let caster =
    cast_state.Caster(
      ..caster,
      other_players: player_state_support.in_range_of_the_caster(units: [ally]),
      players_in_sight: dict.from_list([
        #(ally, player_address(unit_id: ally)),
      ]),
    )
  let assert Ok(#(state, effects)) =
    cast.take(
      cast: state,
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 9,
        bag_index: support.started_bag_index,
        target: ally,
        press: 1,
      )),
      caster:,
      plans:,
      target_of: fn(_) { activate.AnotherPlayer },
      now: support.at(ms: press_ms),
    )
    as "the press at the player in sight is taken"
  let #(_, answered) =
    support.answered_each(
      caster:,
      state:,
      effects:,
      at: press_ms,
      struck_of: fn(_) { [] },
      rolls: [],
      poses: dict.new(),
    )
  list.append(effects, answered)
}

fn player_address(unit_id unit_id: Int) -> player_address.PlayerAddress {
  player_address.PlayerAddress(
    address: map_support.address(number: 2),
    unit_id:,
  )
}

/// The unit and row of each change told to another player.
fn told_rows(effects effects: List(Effect)) -> List(#(Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.OtherPlayerChangeStarts(
        address:,
        source:,
        change: player_change.Applies(player_change.Property(..)),
        ..,
      ) -> Ok(#(address.unit_id, source.effect_id.value))
      _ -> Error(Nil)
    }
  })
}

// ---- procs ----

/// The spell a planted proc casts: Decimate's child, whose rows 113225, 113226 and 179998
/// are aimed at the primary target.
const decimate_child = 48_113

const decimate_child_rows = [113_225, 113_226, 179_998]

/// The planted passive that holds the proc.
const holder_base = 1

/// A proc of the holder's own, fired by a hit it lands, casting `spell` at `aim` after
/// `delay_ms`, with no limit a test reaches.
fn proc(
  casts casts: Spell,
  aim aim: spell_plan.ProcAim,
  delay_ms delay_ms: Int,
) -> ProcRow {
  spell_plan.ProcRow(
    effect_id: Spell4EffectsId(90_001),
    phase_flags: -1,
    holder: spell_plan.HeldByCaster,
    trigger: spell_plan.LandsHit,
    spell: casts,
    chance: 1.0,
    limit: spell_plan.ForLife(count: 100),
    filter: spell_plan.AnySpell,
    aim:,
    event_gate: None,
    holder_gate: None,
    delay_ms:,
    row: lasting.LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
    condition: spell_plan.Always,
    tag: spend.always,
  )
}

/// Every effect of the holder's proc firing once for an event naming `other_unit`, its casts'
/// goes answered and every timer run.
fn fired(
  row row: ProcRow,
  other_unit other_unit: option.Option(Int),
) -> List(#(Int, List(Effect))) {
  let caster = support.caster()
  let holder =
    support.with_effects(
      spell: support.child(spell4_id: 250_101, base: 1),
      kinds: [
        spell_plan.ProcEffect(row),
      ],
    )
  let plans = support.plans_of([holder])
  let #(state, joined) =
    support.standing_started(
      cast: cast_state.new(),
      caster:,
      plans:,
      base: id.Spell4BaseId(holder_base),
      now: support.at(ms: 500),
    )
  let #(state, _) =
    support.answered_as(
      caster:,
      state:,
      effects: joined,
      at: 500,
      struck: [],
      rolls: [],
    )
  let event =
    proc_event.Event(
      trigger: spell_plan.LandsHit,
      other_unit:,
      spell: None,
      holder: None,
    )
  let #(state, effects) =
    cast.procs_fire(
      cast: cast_state.State(..state, pending: [event]),
      caster:,
      now: support.at(ms: press_ms),
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.new(),
      draws: [0],
      rolls: [],
    )
  run(state:, caster:, effects:, struck: [])
}

/// The effects with their goes answered as `struck` and every timer they start run.
fn run(
  state state: State,
  caster caster: Caster,
  effects effects: List(Effect),
  struck struck: List(cast_state.Struck),
) -> List(#(Int, List(Effect))) {
  let #(state, answered) =
    support.answered_as(
      caster:,
      state:,
      effects:,
      at: press_ms,
      struck:,
      rolls: [],
    )
  let effects = list.append(effects, answered)
  let #(_, steps) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects:,
      from_ms: press_ms,
      until_ms:,
    )
  [#(press_ms, effects), ..steps]
}

pub fn a_proc_aimed_at_its_holder_names_the_caster_at_once_and_after_its_delay_test() -> Nil {
  use <- owned_test.run(60_000)
  let casts = spell_tables.client_spell(spell4_id: decimate_child)
  list.each([0, 300], fn(delay_ms) {
    let steps =
      fired(
        row: proc(casts:, aim: spell_plan.AtHolder, delay_ms:),
        other_unit: Some(31),
      )
    assert list.map(given(steps:), fn(one) { #(one.at, one.row) })
      == list.map(decimate_child_rows, fn(row) { #(press_ms + delay_ms, row) })
      as "the proc's spell changes its holder by its rows aimed at the primary target"
  })
}

pub fn a_child_that_borrows_its_caster_as_a_stand_in_changes_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  let child = spell_tables.client_spell(spell4_id: decimate_child)
  let nobody = fn(steps: List(#(Int, List(Effect))), why: String) {
    let effects = list.flat_map(steps, fn(step) { step.1 })
    assert support.started_in(effects:)
      |> list.any(fn(start) { start.spell4_id == decimate_child })
      as { why <> ": the child is cast" }
    assert given(steps:) == [] && support.target_changes(effects:) == []
      as { why <> ": it changes nobody" }
  }

  // A proc aimed at another unit, with none known, is cast at its holder.
  nobody(
    fired(
      row: proc(casts: child, aim: spell_plan.AtOtherUnit, delay_ms: 0),
      other_unit: None,
    ),
    "a proc aimed at another unit with none known",
  )

  // A proc cast at another unit starts its spell's Proxy aimed at the primary target on the
  // holder, as does a periodic Proxy of the same aim at each tick.
  let through = fn(period) {
    starting(child:, target: spell_plan.OnPrimaryTarget, period:)
  }
  nobody(
    fired(
      row: proc(casts: through(None), aim: spell_plan.AtOtherUnit, delay_ms: 0),
      other_unit: Some(31),
    ),
    "a proxy at the primary target of a proc cast at a creature",
  )
  nobody(
    fired(
      row: proc(
        casts: through(every_half_second()),
        aim: spell_plan.AtOtherUnit,
        delay_ms: 0,
      ),
      other_unit: None,
    ),
    "a tick of a proxy at the primary target of a proc with no other unit",
  )

  // The child of a struck creature starts its own Proxy aimed at the primary target on the
  // caster, as Frenzy's does (Spell4 59827, 59836, 83487), whose row would harm the caster.
  let caster = support.caster()
  let #(state, effects) =
    support.pressed_raw_in(
      plans: support.plans_starting_on_each_struck(started: through(None)),
      state: cast_state.new(),
      caster:,
      bag_index: support.started_bag_index,
      target: 31,
      at: press_ms,
    )
  nobody(
    run(state:, caster:, effects:, struck: support.hits([31])),
    "a proxy at the primary target of a struck creature's child",
  )

  // A quest button's cast at a creature (Spell4 25207) with Spell4Effects 999101, a copy of
  // Proxy 83947 aimed at the primary target that starts Decimate's child.
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 83_947,
    id: 999_101,
    with: [
      #("spellId", Integer(25_207)),
      #("dataBits00", Integer(decimate_child)),
    ],
  )
  let effects = quest_button.pressed_at_the_creature(tables:, spell4_id: 25_207)
  nobody(
    [#(press_ms, effects)],
    "a proxy at the primary target of a quest button's cast at a creature",
  )
}

// ---- the whole tables ----

/// The properties a lower value helps: the multipliers of the damage a unit takes and of the
/// time a crowd control holds it (`table_rows -- UnitProperty2 159 160 161 165`).
const lower_helps = [159, 160, 161, 165]

/// Whether a modifier moves its property no way that harms its unit.
fn harmless(modifier modifier: unit_properties.Modifier) -> Bool {
  case modifier {
    unit_properties.Change(property:, multiplier:, flat:, per_level:, ..) ->
      case list.contains(lower_helps, property.value) {
        True -> multiplier <=. 1.0 && flat <=. 0.0 && per_level <=. 0.0
        False -> multiplier >=. 1.0 && flat >=. 0.0 && per_level >=. 0.0
      }
    unit_properties.Conversion(share:, ..) -> share >=. 0.0
  }
}

/// The spells a class ability, at any tier, can truly start on its caster: a child of a Proxy
/// aimed at the caster, of a Proxy aimed at the primary target of a spell that hits no foes,
/// which a press at oneself makes the caster, and of a proc aimed at its holder.
fn started_on_the_caster() -> List(Spell) {
  let tables = client_tables.shared()
  list.append(
    dict.values(spell_plan.plans_with_later(tables:)),
    dict.values(spell_plan.tier_plans(tables:)),
  )
  |> list.flat_map(fn(spell) {
    spell_plan.tree(spell:, started: fn(_) { True })
  })
  |> list.flat_map(fn(spell) {
    let proxied =
      spell_plan.payloads(spell:, as_kind: spell_plan.as_proxy)
      |> list.filter_map(fn(proxy) {
        case proxy.target {
          spell_plan.OnCaster -> Ok(proxy.spell)
          spell_plan.OnPrimaryTarget ->
            case spell.hits_foes {
              True -> Error(Nil)
              False -> Ok(proxy.spell)
            }
          spell_plan.OnEachStruck
          | spell_plan.OnEachOtherStruck
          | spell_plan.OnEachAlly
          | spell_plan.OnEachAllyAndPrimaryTarget -> Error(Nil)
        }
      })
    let procced =
      spell_plan.payloads(spell:, as_kind: spell_plan.as_proc)
      |> list.filter_map(fn(proc) {
        case proc.aim {
          spell_plan.AtHolder -> Ok(proc.spell)
          spell_plan.AtOtherUnit -> Error(Nil)
        }
      })
    list.append(proxied, procced)
  })
  |> list.fold(dict.new(), fn(found, spell) {
    dict.insert(found, spell.spell4_id, spell)
  })
  |> dict.values
}

/// The property rows of a spell aimed at its primary target alone or with the area.
fn target_rows(spell spell: Spell) -> List(#(Int, unit_properties.Modifier)) {
  spell_plan.payloads(spell:, as_kind: spell_plan.as_modifier)
  |> list.filter_map(fn(row) {
    case row.change {
      spell_plan.StruckChange(modifier:, aim:) ->
        case spell_plan.reaches_primary_target(aim:) {
          True -> Ok(#(row.effect_id.value, modifier))
          False -> Error(Nil)
        }
      spell_plan.PropertyChange(..)
      | spell_plan.AbsorbChange(..)
      | spell_plan.LookChange(..) -> Error(Nil)
    }
  })
}

/// The rows of `child` that change the caster when a Proxy aimed at the caster starts it.
fn landing(child child: Spell) -> List(Int) {
  let parent =
    spell_plan.with_proxies(
      spell: support.child(spell4_id: support.parent_spell4_id, base: 3),
      proxies: [
        spell_plan.Proxy(
          ability: None,
          period: None,
          effect_id: Spell4EffectsId(90_002),
          delay_ms: 0,
          phase_flags: -1,
          condition: spell_plan.Always,
          tag: spend.always,
          target: spell_plan.OnCaster,
          spell: child,
          gains: [],
        ),
      ],
    )
  let #(effects, _) =
    support.pressed_and_run(
      spell: parent,
      caster: support.caster(),
      press_ms:,
      until_ms: press_ms,
    )
  given(steps: [#(press_ms, effects)]) |> list.map(fn(one) { one.row })
}

pub fn no_class_abilitys_child_started_on_its_caster_harms_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let children = started_on_the_caster()
  let harmful =
    list.flat_map(children, fn(child) {
      list.filter_map(target_rows(spell: child), fn(row) {
        case harmless(modifier: row.1) {
          True -> Error(Nil)
          False -> Ok(#(child.spell4_id.value, row.0, row.1))
        }
      })
    })
  assert harmful == []
    as "each property row a child on the caster can land helps the caster"
  // Texts 451641, 363752, 491697 and 419979 name these rows as the caster's.
  let landed =
    list.filter(children, fn(child) { target_rows(spell: child) != [] })
    |> list.flat_map(landing)
    |> set.from_list
  assert list.filter([113_225, 93_343, 219_532, 204_776, 102_711], fn(row) {
      !set.contains(landed, row)
    })
    == []
    as "the rows the tooltips give the caster change it"
}
