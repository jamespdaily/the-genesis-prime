//// Drain attacks: a Transference effect (type 5) hurts its foe and pays its caster a share
//// of what it dealt. Expected values come from these places:
//// - `Spell4Effects.effectType.5`: dataBits02 is the multiplier and dataBits03 the flat
////   part of the amount (`0x140565600` case 5); `.dataBits00` says which parts of the
////   damage count and `.share` which vital comes back and how much of the counted damage.
////   Rows: Psychic Frenzy 132109 (both parts, health, 0.25, delayTime 200), Nano Virus
////   86082 (health, 1.0, delayTime 300), its tick 206605 (tickTime 1000 for 5000 ms),
////   Nano Dart 86891 (0.5, no delay), Nano Field 85311 (0.4) and row 575 (multiplier 2.0).
//// - `opcode.0x247.transference`: the entry of type 15 as the client's readers
////   `0x14009f6b0` and, for each heal, `0x14009f610` take it.
//// - The server's choices, each a guess stated where the facts above do not settle it:
////   absorbed damage and overkill never count, the share is rounded down, a heal entry is
////   listed only for a vital that rose, and a dead caster is not healed.

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/combat_log
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription, SpellDamageDescription,
}
import genesis_prime/data/message/spell_effect_damage.{SpellEffectDamage}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_effect_tick
import genesis_prime/data/message/spell_hit_entry.{SpellHitEntry}
import genesis_prime/data/message/transference_heal.{
  type TransferenceHeal, TransferenceHeal,
}
import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/spell4_effects
import genesis_prime/platform/step/step.{type TimerId, Now}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_area.{DamageEffect, TickingDamage}
import genesis_prime/shared/spell/spell_plan.{type Spell, Drain, Spell}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/target_info
import genesis_prime/shared/spell/ticking.{Schedule, Ticks}
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties.{type Source}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/drain
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/combat_log_options
import genesis_prime/unit/life/heal_split
import genesis_prime/unit/spell/strike
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import shared/combat/rating_support
import support/client_tables
import support/fixture_tables
import support/message_support
import support/planted_table.{Integer}
import support/spell_tables
import support/whole_data
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/strike_support
import unitest

/// The planted base 3 is bag index 11 (`cast_support.abilities`).
const bag_of_base_3 = 11

const press_ms = 1000

/// The foe every go strikes, in its third life.
const foe = 10

const frenzy_row = 132_109

const virus_row = 86_082

const virus_tick_row = 206_605

const dart_row = 86_891

fn drain_row(
  effect_id effect_id: Int,
  counts counts: spell_plan.Counted,
  restores restores: effect_kind.Vital,
  share share: Float,
) -> spell_plan.Drain {
  Drain(effect_id: Spell4EffectsId(effect_id), counts:, restores:, share:)
}

/// A drain of the row `effect_id` that gives back the whole health part as health.
fn whole(effect_id effect_id: Int) -> spell_plan.Drain {
  drain_row(
    effect_id:,
    counts: spell_plan.HealthPart,
    restores: effect_kind.Health,
    share: 1.0,
  )
}

/// The planted base 3's spell with these drain rows.
fn drainer(drains drains: List(spell_plan.Drain)) -> Spell {
  Spell(..support.child(spell4_id: 55_377, base: 3), drains:)
}

/// A caster with 500 of its 736 health and 250 of its 450 shield.
fn hurt() -> Caster {
  support.healing_caster(health: 500)
}

fn with_health(health health: Int) -> Caster {
  support.healing_caster(health:)
}

/// A blow that took `health` of the health and `shield` of the shield, with `absorbed`
/// absorbed; `overkill` is the part of `health` the foe did not have.
fn dealt(
  health health: Int,
  shield shield: Int,
  absorbed absorbed: Int,
  overkill overkill: Int,
) -> SpellDamageDescription {
  SpellDamageDescription(
    raw_damage: health + shield + absorbed,
    scaled_raw_damage: health + shield + absorbed,
    absorbed:,
    shield_absorbed: shield,
    health_damage_with_overkill: health,
    overkill:,
    glance: 0,
    killed: case overkill > 0 {
      True -> 1
      False -> 0
    },
    combat_result: combat_result.Hit,
    damage_type: damage_type.Tech,
    hits: [],
  )
}

fn health_dealt(amount amount: Int) -> SpellDamageDescription {
  support.landed_damage(
    amount:,
    killed: 0,
    combat_result: combat_result.Hit,
    damage_type: damage_type.Tech,
  )
}

fn blow(
  effect_id effect_id: Int,
  delay_ms delay_ms: Int,
  damage damage: SpellDamageDescription,
) -> hit.Description {
  hit.Description(spell4_effects_id: effect_id, delay_ms:, damage:)
}

fn struck(
  unit_id unit_id: Int,
  descriptions descriptions: List(hit.Description),
) -> cast_state.Struck {
  support.hit_with(
    unit_id:,
    unit: cast_state.HitCreature(life: 3),
    descriptions:,
    controls: [],
    ticking: [],
  )
}

/// A press of the spell by the caster whose go, answered at once, strikes these units.
fn cast_at(
  spell spell: Spell,
  caster caster: Caster,
  struck units: List(cast_state.Struck),
) -> #(State, List(Effect)) {
  let #(state, effects) = pressed(spell:, caster:)
  support.answered_as(
    caster:,
    state:,
    effects:,
    at: press_ms,
    struck: units,
    rolls: [],
  )
}

/// The press alone, its go's round still open.
fn pressed(
  spell spell: Spell,
  caster caster: Caster,
) -> #(State, List(Effect)) {
  support.pressed_raw_in(
    plans: support.plans_of([spell]),
    state: cast_state.new(),
    caster:,
    bag_index: bag_of_base_3,
    target: 0,
    at: press_ms,
  )
}

/// Every timer the effects started, fired for this caster, with no go striking anyone.
fn later(
  caster caster: Caster,
  state state: State,
  effects effects: List(Effect),
) -> List(#(Int, List(Effect))) {
  support.run_timers_each(
    caster:,
    state:,
    effects:,
    from_ms: press_ms,
    struck_of: fn(_) { [] },
  ).1
}

fn all(steps steps: List(#(Int, List(Effect)))) -> List(Effect) {
  list.flat_map(steps, fn(step) { step.1 })
}

/// Each entry's struck unit, damage and the heals it lists.
fn told(
  effects effects: List(Effect),
) -> List(#(Int, Int, List(TransferenceHeal))) {
  list.map(support.drain_logs(effects:), fn(log) {
    #(log.target_unit_id, log.damage_amount, log.heals)
  })
}

/// The heals the effects start on the caster, each with its source, vital and amount.
fn heals(
  effects effects: List(Effect),
) -> List(#(Source, effect_kind.Vital, Int)) {
  list.filter_map(support.caster_change_starts(effects:), fn(start) {
    case start.1 {
      cast_state.Heal(vital:, amount:, ..) -> Ok(#(start.0, vital, amount))
      _ -> Error(Nil)
    }
  })
}

/// A heal entry of the caster for the Vital `vital`.
fn healed(
  vital vital: Int,
  amount amount: Int,
  overheal overheal: Int,
) -> TransferenceHeal {
  TransferenceHeal(
    unit_healed: 7,
    heal_amount: amount,
    vital_type: vital,
    overheal:,
    absorption: 0,
  )
}

fn health_healed(amount amount: Int) -> TransferenceHeal {
  healed(vital: cast_state.health_vital, amount:, overheal: 0)
}

/// The id and delay of the one timer the effects start with this delay.
fn timer_of(effects effects: List(Effect), after_ms after_ms: Int) -> TimerId {
  let assert [timer] =
    list.filter(support.started_timers(effects:), fn(started) {
      started.1 == after_ms
    })
    as "one timer of the delay is started"
  timer.0
}

/// The client's Spell4Effects row `id` from the fixture.
fn row(id id: Int) -> spell4_effects.Spell4Effects {
  spell_tables.effect_row_in(tables: fixture_tables.shared(), id:)
}

fn read_rows(
  rows rows: List(#(Int, Int)),
) -> List(Result(spell_plan.Drain, spell_plan.PlanError)) {
  list.map(rows, fn(named) { spell_plan.drain_of(named.0, row(id: named.1)) })
}

// ---- the rows ----

/// The name of an error's variant, without the values it holds, so a failure of this test
/// prints ids and reasons and no value of a client row.
fn reason(of error: error) -> String {
  let assert [name, ..] = string.split(string.inspect(error), on: "(")
  name
}

/// Every type 5 row of the client's tables, read as the plan reads a row and then as the
/// area reads a blow: the rows that are not read, each with its reason.
pub fn every_transference_row_is_read_or_names_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let rows = spell_tables.rows_read(tables:, effect_type: 5)
  assert list.length(rows) == 559 as "the client's type 5 rows"
  let unread =
    list.filter_map(rows, fn(found) {
      let #(row, reading) = found
      case reading {
        Ok(spell_plan.ReadByArea) ->
          case
            spell_area.damage_row_of(
              tables:,
              spell4_id: row.spell_id,
              effect: row,
            )
          {
            Ok(_) -> Error(Nil)
            Error(why) -> Ok(#(row.id, reason(of: why)))
          }
        Ok(spell_plan.LeftOut(why:)) -> Ok(#(row.id, reason(of: why)))
        Ok(spell_plan.Applied(_)) | Ok(spell_plan.Held(_)) ->
          Ok(#(row.id, "not read by the area"))
        Ok(spell_plan.ReadByActivation) ->
          Ok(#(row.id, "read by the activation"))
        Error(why) -> Ok(#(row.id, reason(of: why)))
      }
    })
  let of_another_reason =
    list.filter(unread, fn(found) {
      !list.contains(["AimNotRead", "FormulaNotRead"], found.1)
    })
  assert of_another_reason == []
    as "a Transference row is read, or its aim or its formula is not, which leaves out that row alone"
}

/// The rows of the Stalker's and the Esper's drains, and row 575 of another spell.
pub fn a_transference_row_names_what_counts_what_it_restores_and_its_share_test() -> Nil {
  use <- owned_test.run(60_000)
  let named = [575, 85_311, 86_082, 86_891, 132_109, 206_605]
  let readings =
    spell_tables.rows_read_where(
      tables: fixture_tables.shared(),
      keep: fn(effect) { list.contains(named, effect.id) },
    )
  assert list.map(readings, fn(reading) { { reading.0 }.id }) == named
    as "the fixture holds each named row"
  assert list.all(readings, fn(reading) {
    case reading.1 {
      Ok(spell_plan.ReadByArea) -> True
      _ -> False
    }
  })
    as "each is read by the area, as a damage row is"
  assert read_rows(rows: [
      #(418, 575),
      #(39_185, 85_311),
      #(39_361, 86_082),
      #(39_581, 86_891),
      #(55_377, 132_109),
      #(70_744, 206_605),
    ])
    == [
      Ok(drain_row(575, spell_plan.HealthPart, effect_kind.Health, 1.0)),
      Ok(drain_row(
        85_311,
        spell_plan.BothParts,
        effect_kind.Health,
        0.4000000059604645,
      )),
      Ok(whole(virus_row)),
      Ok(drain_row(dart_row, spell_plan.HealthPart, effect_kind.Health, 0.5)),
      Ok(drain_row(frenzy_row, spell_plan.BothParts, effect_kind.Health, 0.25)),
      Ok(whole(virus_tick_row)),
    ]
    as "dataBits00 counts, dataBits01 the vital, dataBits05 the share"
  // Synthetic: row 132109 with a column the server does not know. 2143289344 is a NaN.
  let unread = fn(changed: spell4_effects.Spell4Effects) {
    case spell_plan.drain_of(55_377, changed) {
      Error(spell_plan.DrainNotRead(column:, bits:, ..)) -> Ok(#(column, bits))
      _ -> Error(Nil)
    }
  }
  let frenzy = row(id: frenzy_row)
  assert [
      unread(spell4_effects.Spell4Effects(..frenzy, data_bits00: 4)),
      unread(spell4_effects.Spell4Effects(..frenzy, data_bits01: 3)),
      unread(spell4_effects.Spell4Effects(..frenzy, data_bits05: 2_143_289_344)),
    ]
    == [
      Ok(#("dataBits00", 4)),
      Ok(#("dataBits01", 3)),
      Ok(#("dataBits05", 2_143_289_344)),
    ]
    as "a row the server cannot read names its column and value"
}

/// The formula of the row `effect` of spell `spell4_id` as the area reads it.
fn formula(
  spell4_id spell4_id: Int,
  effect effect: spell4_effects.Spell4Effects,
) -> #(Float, Float, List(damage.Parameter)) {
  let assert Ok(spell_area.Once(effect: read)) =
    spell_area.damage_row_of(
      tables: fixture_tables.shared(),
      spell4_id:,
      effect:,
    )
    as "the row is read as a blow that strikes once"
  #(read.formula.multiplier, read.formula.base, read.formula.parameters)
}

pub fn a_transference_row_takes_its_amount_from_data_bits_02_and_03_test() -> Nil {
  use <- owned_test.run(60_000)
  let frenzy = row(id: frenzy_row)
  let #(multiplier, base, parameters) =
    formula(spell4_id: 55_377, effect: frenzy)
  assert #(multiplier, base) == #(1.0, 0.0)
    as "row 132109: dataBits02 is 1.0 and dataBits03 0; dataBits00, 3, is no multiplier"
  assert list.take(parameters, 2)
    == [
      damage.Parameter(kind: 12, value: frenzy.parameter_value00),
      damage.Parameter(kind: 10, value: frenzy.parameter_value01),
    ]
    as "the parameters are those of a damage row"
  let #(multiplier, base, _) = formula(spell4_id: 418, effect: row(id: 575))
  assert #(multiplier, base) == #(2.0, 0.0) as "row 575's dataBits02 is 2.0"
  // Synthetic: row 132109 with a flat part of 40.
  let flat = spell4_effects.Spell4Effects(..frenzy, data_bits03: 40)
  assert formula(spell4_id: 55_377, effect: flat).1 == 40.0
    as "dataBits03 is the flat part, read as an integer"
}

// ---- the share ----

pub fn the_share_counts_the_damage_its_row_names_test() -> Nil {
  use <- owned_test.run(5000)
  let shielded = dealt(health: 60, shield: 40, absorbed: 0, overkill: 0)
  let absorbed = dealt(health: 0, shield: 0, absorbed: 50, overkill: 0)
  let killing = dealt(health: 60, shield: 40, absorbed: 0, overkill: 25)
  let rows = [
    #("health", spell_plan.HealthPart, 1.0, shielded, 60),
    #("shield", spell_plan.ShieldPart, 1.0, shielded, 40),
    #("both", spell_plan.BothParts, 1.0, shielded, 100),
    #("all of it absorbed", spell_plan.BothParts, 1.0, absorbed, 0),
    #("overkill, health", spell_plan.HealthPart, 1.0, killing, 35),
    #("overkill, both", spell_plan.BothParts, 1.0, killing, 75),
    #("7.5 is 7", spell_plan.HealthPart, 0.25, health_dealt(amount: 30), 7),
    #("0.5 is 0", spell_plan.HealthPart, 0.5, health_dealt(amount: 1), 0),
  ]
  list.each(rows, fn(case_) {
    let #(name, counts, share, damage, expected) = case_
    let row = drain_row(frenzy_row, counts, effect_kind.Health, share)
    assert drain.share(row, damage) == expected as name
  })
}

pub fn a_drain_restores_the_vital_its_row_names_test() -> Nil {
  use <- owned_test.run(60_000)
  let frenzy = row(id: frenzy_row)
  assert [
      spell_plan.drain_of(55_377, frenzy),
      spell_plan.drain_of(
        55_377,
        spell4_effects.Spell4Effects(..frenzy, data_bits01: 2),
      ),
    ]
    == [
      Ok(drain_row(frenzy_row, spell_plan.BothParts, effect_kind.Health, 0.25)),
      Ok(drain_row(frenzy_row, spell_plan.BothParts, effect_kind.Shield, 0.25)),
    ]
    as "dataBits01 1 gives health back and 2 the shield"
  let rows = [
    #(effect_kind.Health, cast_state.health_vital),
    #(effect_kind.Shield, cast_state.shield_vital),
  ]
  list.each(rows, fn(case_) {
    let #(vital, vital_type) = case_
    let spell =
      drainer(drains: [
        drain_row(frenzy_row, spell_plan.HealthPart, vital, 1.0),
      ])
    let #(_, effects) =
      cast_at(spell:, caster: hurt(), struck: [
        struck(unit_id: foe, descriptions: [
          blow(effect_id: frenzy_row, delay_ms: 0, damage: health_dealt(60)),
        ]),
      ])
    let id = support.pressed_id(effects:)
    assert heals(effects:)
      == [#(support.source_of(cast_id: id, effect_id: frenzy_row), vital, 60)]
      as "the vital the row names is raised"
    assert told(effects:)
      == [#(foe, 60, [healed(vital: vital_type, amount: 60, overheal: 0)])]
      as "and the entry names it by its Vital id"
    assert list.filter_map(support.tells(effects:), fn(news) {
        case news {
          unit_news.DrainLogged(log:) -> Ok(log)
          _ -> Error(Nil)
        }
      })
      == support.drain_logs(effects:)
      as "the players who see the caster are told the same entry"
  })
}

pub fn a_drain_heals_as_any_heal_of_the_caster_does_test() -> Nil {
  use <- owned_test.run(60_000)
  let scaled = fn(health, outgoing, incoming, to_shield) {
    cast_state.Caster(
      ..with_health(health:),
      heal_scaling: heal_split.Scaling(outgoing:, incoming:, to_shield:),
    )
  }
  let one = [#(foe, 40)]
  let rows = [
    #("healing given and taken", scaled(100, 1.5, 2.0, 0.0), one, [
      #(foe, 40, [health_healed(amount: 120)]),
    ]),
    #("half of a health heal to the shield", scaled(100, 1.0, 1.0, 0.5), one, [
      #(foe, 40, [
        health_healed(amount: 20),
        healed(vital: cast_state.shield_vital, amount: 20, overheal: 0),
      ]),
    ]),
    #("room for half", with_health(health: 716), one, [
      #(foe, 40, [
        healed(vital: cast_state.health_vital, amount: 40, overheal: 20),
      ]),
    ]),
    #("full health", with_health(health: 736), one, [#(foe, 40, [])]),
    #(
      "two foes share the room of 30",
      with_health(health: 706),
      [#(foe, 20), #(11, 20)],
      [
        #(foe, 20, [health_healed(amount: 20)]),
        #(11, 20, [
          healed(vital: cast_state.health_vital, amount: 20, overheal: 10),
        ]),
      ],
    ),
  ]
  list.each(rows, fn(case_) {
    let #(name, caster, foes, expected) = case_
    let #(_, effects) =
      cast_at(
        spell: drainer(drains: [whole(frenzy_row)]),
        caster:,
        struck: list.map(foes, fn(one) {
          struck(unit_id: one.0, descriptions: [
            blow(
              effect_id: frenzy_row,
              delay_ms: 0,
              damage: health_dealt(one.1),
            ),
          ])
        }),
      )
    assert told(effects:) == expected as name
    assert list.map(heals(effects:), fn(heal) { heal.2 })
      == list.map(foes, fn(one) { one.1 })
      as {
        name
        <> ": the heal starts with the share, which the life scales as any heal"
      }
  })
}

pub fn the_go_lists_a_drain_row_without_a_damage_description_test() -> Nil {
  use <- owned_test.run(5000)
  let critical =
    SpellDamageDescription(
      ..health_dealt(amount: 60),
      combat_result: combat_result.Critical,
    )
  let beside = health_dealt(amount: 9)
  let #(_, effects) =
    cast_at(
      spell: drainer(drains: [whole(frenzy_row)]),
      caster: hurt(),
      struck: [
        struck(unit_id: foe, descriptions: [
          blow(effect_id: frenzy_row, delay_ms: 200, damage: critical),
          blow(effect_id: 96_125, delay_ms: 0, damage: beside),
        ]),
      ],
    )
  let assert [target] = support.go_targets(effects:)
  assert target.combat_result == combat_result.Critical
    as "the drain's critical hit still marks the target"
  assert list.map(target.effects, fn(effect) {
      #(effect.spell4_effects_id, effect.result)
    })
    == [
      #(frenzy_row, target_info.bit()),
      #(
        96_125,
        spell_effect_result.Damage(SpellEffectDamage(description: beside)),
      ),
    ]
    as "the drain row is listed plain: its damage is shown by the 0x247 alone, and the damage row beside it keeps its description"
}

// ---- when it lands ----

pub fn a_life_drain_shows_and_pays_back_its_extra_hit_test() -> Nil {
  use <- owned_test.run(60_000)
  // A blow of 60 with an extra hit (`opcode.0x7f4.hit_entry`, kind 2): the entry's amount
  // is what the health took, its overkill apart, and each hit has its own transference
  // line (0x247 type 15) and its own heal.
  list.each(
    [
      #("the foe lives", 18, 0, 0),
      #("the extra hit kills the foe, with 20 over", 10, 20, 1),
    ],
    fn(case_) {
      let #(name, amount, overkill, killed) = case_
      let main = health_dealt(60)
      let damage =
        SpellDamageDescription(..main, killed:, hits: [
          SpellHitEntry(
            raw_damage: amount + overkill,
            amount:,
            overheal: 0,
            absorption: 0,
            shield: 0,
            glance: 0,
            overkill:,
            kind: 2,
          ),
        ])
      let #(_, effects) =
        cast_at(
          spell: drainer(drains: [whole(dart_row)]),
          caster: hurt(),
          struck: [
            struck(unit_id: foe, descriptions: [
              blow(effect_id: dart_row, delay_ms: 0, damage:),
            ]),
          ],
        )
      assert told(effects:)
        == [
          #(foe, 60, [health_healed(60)]),
          #(foe, amount, [health_healed(amount)]),
        ]
        as name
      assert list.map(heals(effects:), fn(heal) { heal.2 }) == [60, amount]
        as name
      // A drain's pay back is no heal that can multi-heal.
      assert list.all(support.caster_change_starts(effects:), fn(start) {
        case start.1 {
          cast_state.Heal(multi:, ..) -> multi == None
          _ -> True
        }
      })
        as name
    },
  )
}

pub fn a_drain_shows_and_heals_after_its_rows_delay_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #("Nano Dart, at the go", dart_row, 0, health_dealt(60), False),
    #("Psychic Frenzy, after 200 ms", frenzy_row, 200, health_dealt(60), False),
    #("Nano Virus, after 300 ms", virus_row, 300, health_dealt(60), False),
    #(
      "the foe has died",
      virus_row,
      300,
      dealt(health: 70, shield: 0, absorbed: 0, overkill: 10),
      False,
    ),
    #("the foe has left", virus_row, 300, health_dealt(60), True),
  ]
  list.each(rows, fn(case_) {
    let #(name, effect_id, delay_ms, damage, leaves) = case_
    let caster = hurt()
    let #(state, effects) =
      cast_at(spell: drainer(drains: [whole(effect_id)]), caster:, struck: [
        struck(unit_id: foe, descriptions: [
          blow(effect_id:, delay_ms:, damage:),
        ]),
      ])
    let id = support.pressed_id(effects:)
    assert support.finished_ids(support.writes(effects:)) == [id]
      as { name <> ": the cast has finished at the go" }
    // A foe that dies or leaves is removed from the caster's client during the delay.
    let #(state, removed) = case leaves {
      True ->
        cast_proc.unit_removed(cast: state, unit_id: foe, now_ms: press_ms + 1)
      False -> #(state, [])
    }
    assert removed == [] as { name <> ": the foe's removal cancels no drain" }
    let fired = later(caster:, state:, effects:)
    let paid =
      list.filter_map([#(press_ms, effects), ..fired], fn(step) {
        case told(effects: step.1), heals(effects: step.1) {
          [], [] -> Error(Nil)
          entries, started -> Ok(#(step.0, entries, started))
        }
      })
    assert paid
      == [
        #(press_ms + delay_ms, [#(foe, 60, [health_healed(amount: 60)])], [
          #(support.source_of(cast_id: id, effect_id:), effect_kind.Health, 60),
        ]),
      ]
      as { name <> ": the hit shows and the heal lands after the delay" }
  })
}

/// The cast's tick row 206605: every 1000 ms for 5000 ms.
fn ticking_virus() -> spell_area.TickingDamage {
  TickingDamage(
    damage: DamageEffect(
      effect_id: Spell4EffectsId(virus_tick_row),
      damage_type: 2,
      delay_ms: 0,
      phase_flags: -1,
      aim: spell_plan.AimsAtArea,
      formula: damage.Formula(multiplier: 1.0, base: 0.0, parameters: []),
      threat_multiplier: 1.0,
      condition: spell_plan.Always,
      tag: spend.always,
    ),
    schedule: Schedule(
      delay_ms: 0,
      tick_ms: 1000,
      duration_ms: 5000,
      count: Ticks(5),
    ),
  )
}

fn ticking_foe() -> cast_state.Struck {
  support.hit_with(
    unit_id: foe,
    unit: cast_state.HitCreature(life: 3),
    descriptions: [],
    controls: [],
    ticking: [ticking_virus()],
  )
}

fn tick_blow(killing killing: Bool) -> hit.Description {
  let damage = case killing {
    True -> dealt(health: 20, shield: 0, absorbed: 0, overkill: 12)
    False -> health_dealt(amount: 8)
  }
  blow(effect_id: virus_tick_row, delay_ms: 0, damage:)
}

/// The tick asked by the timers of 1000 ms among `effects`, fired at `ms`: the state,
/// the step's effects and the strike it asks.
fn ticked_at(
  state state: State,
  effects effects: List(Effect),
  ms ms: Int,
) -> #(State, List(Effect), cast_state.TickAsked) {
  let #(state, effects) =
    support.fired_raw_as(
      caster: hurt(),
      state:,
      timer: timer_of(effects:, after_ms: 1000),
      at: ms,
    )
  let assert [asked] = support.tick_strikes(effects:)
    as "one tick asks its unit"
  #(state, effects, asked)
}

fn answered_tick(
  state state: State,
  asked asked: cast_state.TickAsked,
  struck struck: option.Option(cast_state.Struck),
  ms ms: Int,
) -> #(State, List(Effect)) {
  cast.ticked(
    cast: state,
    caster: hurt(),
    now: support.at(ms:),
    asked:,
    struck:,
  )
}

fn virus_cast() -> #(State, List(Effect)) {
  cast_at(
    spell: drainer(drains: [whole(virus_tick_row)]),
    caster: hurt(),
    struck: [ticking_foe()],
  )
}

pub fn a_drain_tick_is_logged_and_heals_with_no_tick_message_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) = virus_cast()
  let id = support.pressed_id(effects:)
  let #(state, first, asked) = ticked_at(state:, effects:, ms: 2000)
  let #(_, answered) =
    answered_tick(
      state:,
      asked:,
      struck: Some(
        struck(unit_id: foe, descriptions: [tick_blow(killing: False)]),
      ),
      ms: 2000,
    )
  assert #(told(effects: answered), heals(effects: answered))
    == #([#(foe, 8, [health_healed(amount: 8)])], [
      #(
        support.source_of(cast_id: id, effect_id: virus_tick_row),
        effect_kind.Health,
        8,
      ),
    ])
    as "a tick pays at once"
  assert support.frames_of(
      message_id: spell_effect_tick.message_id,
      effects: answered,
    )
    == []
    as "a draining tick writes no 0x7f8: the 0x247 shows it"
  let #(_, second, _) = ticked_at(state:, effects: first, ms: 3000)
  assert support.tick_strikes(effects: second) != [] as "the ticks go on"

  // The first tick kills: its share is still paid and no tick follows.
  let #(state, effects) = virus_cast()
  let #(state, first, asked) = ticked_at(state:, effects:, ms: 2000)
  let #(state, answered) =
    answered_tick(
      state:,
      asked:,
      struck: Some(
        struck(unit_id: foe, descriptions: [tick_blow(killing: True)]),
      ),
      ms: 2000,
    )
  assert told(effects: answered) == [#(foe, 8, [health_healed(amount: 8)])]
    as "the killing tick pays what the foe had"
  let after =
    all(later(caster: hurt(), state:, effects: list.append(first, answered)))
  assert support.tick_strikes(effects: after) == [] as "the kill ends the ticks"
}

// ---- what pays nothing ----

fn frenzy_blow() -> hit.Description {
  blow(effect_id: frenzy_row, delay_ms: 0, damage: health_dealt(60))
}

fn frenzy_cast(
  struck units: List(cast_state.Struck),
) -> #(State, List(Effect)) {
  cast_at(
    spell: drainer(drains: [whole(frenzy_row)]),
    caster: hurt(),
    struck: units,
  )
}

fn payments(effects effects: List(Effect)) -> #(Int, Int) {
  #(list.length(support.drain_logs(effects:)), list.length(heals(effects:)))
}

fn at(ms ms: Int) -> step.Now {
  Now(monotonic_ms: ms, filetime: 0)
}

fn landed(
  descriptions descriptions: List(hit.Description),
) -> strike_tell.Outcome {
  strike_tell.Landed(
    descriptions:,
    controls: [],
    armor_removed: 0,
    gates_passed: [],
    stack: None,
  )
}

/// Each round the strike rule closed with a go, taken by the cast rule in turn.
fn rounds_taken(
  state state: State,
  closed closed: List(strike.Effect),
) -> #(State, List(Effect)) {
  list.fold(
    strike_support.rounds_closed(effects: closed),
    #(state, []),
    fn(so_far, round) {
      let #(state, done) = so_far
      let #(asked, units, _) = round
      let #(state, more) =
        support.went(
          cast: state,
          caster: hurt(),
          now: support.at(ms: press_ms),
          cast_id: asked.cast_id,
          phase: asked.phase,
          struck: units,
        )
      #(state, list.append(done, more))
    },
  )
}

fn ticks_taken(
  state state: State,
  closed closed: List(strike.Effect),
) -> #(State, List(Effect)) {
  list.fold(
    strike_support.ticks_closed(effects: closed),
    #(state, []),
    fn(so_far, round) {
      let #(state, done) = so_far
      let #(state, more) =
        answered_tick(state:, asked: round.0, struck: round.1, ms: 2000)
      #(state, list.append(done, more))
    },
  )
}

/// The press's go told to the creature through the strike round, its answer given twice.
fn answered_twice() -> #(Int, Int) {
  let spell = drainer(drains: [whole(frenzy_row)])
  let #(state, effects) = pressed(spell:, caster: hurt())
  let assert [asked] = support.goes_asked(effects:) as "the press asks its go"
  let selection = strike_support.selection(asked:, units: [foe], damaging: True)
  let #(round, _) =
    strike.begin(
      strike: strike.new(),
      selection:,
      attacker: strike_support.attacker(),
      formulas: rating_support.formulas(),
      entropy: strike_support.seed_for(selection:),
      gate: strike_support.passes_all(),
      now: at(ms: press_ms),
    )
  let answer =
    strike_tell.Answered(
      key: strike_tell.Key(
        cast_id: asked.cast_id,
        occasion: strike_tell.AtGo(phase: asked.phase),
        unit_id: foe,
      ),
      outcome: landed(descriptions: [frenzy_blow()]),
    )
  let #(round, first) =
    strike.answered(strike: round, answer:, now: at(ms: press_ms))
  let #(_, second) =
    strike.answered(strike: round, answer:, now: at(ms: press_ms))
  let #(state, paid) = rounds_taken(state:, closed: first)
  let #(_, again) = rounds_taken(state:, closed: second)
  payments(effects: list.append(paid, again))
}

fn tick_answer(asked asked: cast_state.TickAsked) -> strike_tell.Answered {
  strike_tell.Answered(
    key: strike_tell.Key(
      cast_id: asked.cast_id,
      occasion: strike_tell.AtTick(
        effect_id: asked.effect_id,
        go: asked.go,
        tick: asked.tick,
      ),
      unit_id: asked.unit_id,
    ),
    outcome: landed(descriptions: [tick_blow(killing: False)]),
  )
}

fn begun_tick(
  round round: strike.State,
  asked asked: cast_state.TickAsked,
  ms ms: Int,
) -> strike.State {
  strike.begin_tick(
    strike: round,
    asked:,
    attacker: strike_support.attacker(),
    formulas: rating_support.formulas(),
    entropy: <<0:size(96), strike_support.missing_word:size(32)>>,
    now: at(ms:),
  ).0
}

/// The first tick answered in time and the second only after its round's deadline.
fn answered_late() -> #(Int, Int) {
  let #(state, effects) = virus_cast()
  let #(state, first, asked) = ticked_at(state:, effects:, ms: 2000)
  let round = begun_tick(round: strike.new(), asked:, ms: 2000)
  let #(round, closed) =
    strike.answered(
      strike: round,
      answer: tick_answer(asked:),
      now: at(ms: 2000),
    )
  let #(state, paid) = ticks_taken(state:, closed:)
  let #(state, _, asked) = ticked_at(state:, effects: first, ms: 3000)
  let round = begun_tick(round:, asked:, ms: 3000)
  let #(round, deadline) = strike.timer_fired(strike: round, now: at(ms: 4000))
  let #(state, left_out) = ticks_taken(state:, closed: deadline)
  let #(_, late) =
    strike.answered(
      strike: round,
      answer: tick_answer(asked:),
      now: at(ms: 4500),
    )
  let #(_, after) = ticks_taken(state:, closed: late)
  payments(effects: list.flatten([paid, left_out, after]))
}

/// A tick answered after the caster's death ended the cast and its ticking rows.
fn answered_after_the_row_ended() -> #(Int, Int) {
  let #(state, effects) = virus_cast()
  let #(state, first, asked) = ticked_at(state:, effects:, ms: 2000)
  let hit =
    Some(struck(unit_id: foe, descriptions: [tick_blow(killing: False)]))
  let #(state, paid) = answered_tick(state:, asked:, struck: hit, ms: 2000)
  let #(state, _, asked) = ticked_at(state:, effects: first, ms: 3000)
  let #(state, ended) =
    cast.died(cast: state, caster: hurt(), now: support.at(ms: 3000))
  let #(_, after) = answered_tick(state:, asked:, struck: hit, ms: 3000)
  payments(effects: list.flatten([paid, ended, after]))
}

/// The go's round still open when the client cancels the cast.
fn cancelled_while_open() -> #(Int, Int) {
  let spell =
    Spell(
      ..drainer(drains: [whole(frenzy_row)]),
      method: spell_plan.Normal,
      cast_time_ms: 0,
    )
  let plans = support.plans_of([spell])
  let #(state, effects) = pressed(spell:, caster: hurt())
  let assert Ok(#(state, cancelled)) =
    support.cancelled_in(
      plans:,
      state:,
      cast_id: support.pressed_id(effects:),
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: press_ms,
    )
    as "the cancel of a cast whose round is open is taken"
  let #(_, answered) =
    support.answered_as(
      caster: hurt(),
      state:,
      effects:,
      at: press_ms,
      struck: [struck(unit_id: foe, descriptions: [frenzy_blow()])],
      rolls: [],
    )
  payments(effects: list.append(cancelled, answered))
}

pub fn a_strike_that_does_not_land_drains_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let landing = frenzy_cast(struck: [struck(foe, [frenzy_blow()])]).1
  assert payments(effects: landing) == #(1, 1) as "one that lands pays once"
  assert payments(
      effects: frenzy_cast(struck: [cast_state.Deflected(unit_id: foe)]).1,
    )
    == #(0, 0)
    as "deflected"
  assert payments(
      effects: frenzy_cast(struck: [
        cast_state.Immune(
          unit_id: foe,
          unit: cast_state.HitCreature(life: 3),
          controls: [],
          armor_removed: 0,
          ticking: [],
        ),
      ]).1,
    )
    == #(0, 0)
    as "immune"
  assert payments(effects: frenzy_cast(struck: []).1) == #(0, 0) as "no answer"
  assert cancelled_while_open() == #(0, 0)
    as "cancelled while its round is open"
  assert answered_twice() == #(1, 1) as "a creature's answer told twice"
  assert answered_late() == #(1, 1) as "a late answer to a tick"
  assert answered_after_the_row_ended() == #(1, 1)
    as "a tick whose lasting row ended while its round was open"
}

pub fn a_dead_caster_is_not_healed_by_its_drain_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    cast_at(spell: drainer(drains: [whole(virus_row)]), caster: hurt(), struck: [
      struck(unit_id: foe, descriptions: [
        blow(effect_id: virus_row, delay_ms: 300, damage: health_dealt(60)),
      ]),
    ])
  let timer = timer_of(effects:, after_ms: 300)
  let #(state, died) =
    cast.died(cast: state, caster: hurt(), now: support.at(ms: 1100))
  assert !list.contains(support.cancelled_timers(effects: died), timer)
    as "the hit was dealt and is still to be shown"
  let dead = cast_state.Caster(..with_health(health: 0), dead: True)
  let #(_, fired) = support.fired_raw_as(caster: dead, state:, timer:, at: 1300)
  assert told(effects: fired) == [#(foe, 60, [])] as "the damage is logged"
  assert heals(effects: fired) == [] as "and the dead caster stays dead"
}

pub fn a_caster_that_leaves_before_its_drain_lands_is_paid_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    cast_at(spell: drainer(drains: [whole(virus_row)]), caster: hurt(), struck: [
      struck(unit_id: foe, descriptions: [
        blow(effect_id: virus_row, delay_ms: 300, damage: health_dealt(60)),
      ]),
    ])
  let timer = timer_of(effects:, after_ms: 300)
  // The player's leaving, as `unit/player/leave` takes it.
  let #(state, left) = cast_tick.left(cast: state)
  assert list.contains(support.cancelled_timers(effects: left), timer)
    as "the timer ends with the unit"
  let #(_, fired) =
    support.fired_raw_as(caster: hurt(), state:, timer:, at: 1300)
  assert payments(effects: list.append(left, fired)) == #(0, 0)
    as "nothing is paid"
}

// ---- the client's bytes ----

pub fn a_combat_log_transference_matches_the_clients_layout_test() -> Nil {
  use <- owned_test.run(5000)
  // 60 of the health with 10 of it overkill, 40 of the shield, 5 absorbed, 3 glanced.
  let damage =
    SpellDamageDescription(
      ..dealt(health: 60, shield: 40, absorbed: 5, overkill: 10),
      glance: 3,
    )
  let health = healed(vital: cast_state.health_vital, amount: 75, overheal: 12)
  let shield = healed(vital: cast_state.shield_vital, amount: 4, overheal: 0)
  let heal_fields = fn(heal: TransferenceHeal) {
    [
      #(32, heal.unit_healed),
      #(32, heal.heal_amount),
      #(5, heal.vital_type),
      #(32, heal.overheal),
      #(32, heal.absorption),
    ]
  }
  list.each([[], [health], [health, shield]], fn(entries) {
    let log =
      cast_frame.transference_log(
        caster_unit_id: 7,
        unit_id: foe,
        spell4_id: Spell4Id(55_377),
        damage:,
        heals: entries,
      )
    // `0x14009f6b0`: the type in 6 bits, nDamageAmount, eDamageType in 3, nShield,
    // nAbsorption, nOverkill, nGlanceAmount, bTargetVulnerable in 1, the counted heals,
    // then the caster, the target, the spell in 18 and the combat result in 4.
    let expected =
      message_support.packed(
        list.flatten([
          [#(6, 15), #(32, 50), #(3, 2), #(32, 40), #(32, 5), #(32, 10)],
          [#(32, 3), #(1, 0), #(32, list.length(entries))],
          list.flat_map(entries, heal_fields),
          [#(32, 7), #(32, foe), #(18, 55_377), #(4, 2)],
        ]),
      )
    let frame = cast_frame.transference_logged_frame(log:)
    assert #(frame.message_id, frame.body) == #(combat_log.message_id, expected)
    assert cast_frame.transference_logged(log:)
      == cast_state.SendLogged(
        frame:,
        kind: combat_log_options.transference,
        unit_id: 7,
      )
      as "the caster's own combat log options decide"
  })
}

// ---- a target gate ----

pub fn a_drain_row_behind_a_target_gate_pays_only_from_a_unit_that_passes_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: row 132109 behind target prerequisite 960, which a damage row of the
  // client's names.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: frenzy_row,
    with: [#("prerequisiteIdTargetApply", Integer(960))],
  )
  let assert Ok(areas) = spell_area.build(tables:) as "the areas build"
  let assert Ok(area) = spell_area.of_spell(areas:, spell4_id: Spell4Id(55_377))
    as "Psychic Frenzy strikes"
  let assert [effect] =
    list.filter(area.damage, fn(effect) {
      effect.effect_id == Spell4EffectsId(frenzy_row)
    })
    as "the drain row strikes as a damage row does"
  let #(state, effects) =
    pressed(spell: drainer(drains: [whole(frenzy_row)]), caster: hurt())
  let assert [asked] = support.goes_asked(effects:) as "the press asks its go"
  let only_the_first = fn(_, side, _, rolls) {
    case side {
      cast_state.UnitSide(unit_id:) if unit_id != foe -> #(
        cast_state.GateFails,
        rolls,
      )
      _ -> #(cast_state.Starts, rolls)
    }
  }
  let #(round, begun) =
    strike.begin(
      strike: strike.new(),
      selection: strike.Selection(
        ..strike_support.selection(asked:, units: [foe, 11], damaging: True),
        blows: [effect],
      ),
      attacker: strike_support.attacker(),
      formulas: rating_support.formulas(),
      entropy: <<
        0:size(192),
        strike_support.missing_word:size(32),
        strike_support.missing_word:size(32),
      >>,
      gate: only_the_first,
      now: at(ms: press_ms),
    )
  // Each unit told a strike answers with a description of each blow it was told.
  let told_units = strike_support.creatures_told(effects: begun)
  let #(_, closed) =
    list.fold(told_units, #(round, []), fn(so_far, one) {
      let #(round, done) = so_far
      let #(unit_id, _, tell) = one
      let #(round, more) =
        strike.answered(
          strike: round,
          answer: strike_tell.Answered(
            key: strike_tell.Key(
              cast_id: asked.cast_id,
              occasion: strike_tell.AtGo(phase: asked.phase),
              unit_id:,
            ),
            outcome: landed(
              descriptions: list.map(tell.offence.blows, fn(_) { frenzy_blow() }),
            ),
          ),
          now: at(ms: press_ms),
        )
      #(round, list.append(done, more))
    })
  let #(_, paid) = rounds_taken(state:, closed:)
  assert list.map(support.drain_logs(effects: paid), fn(log) {
      log.target_unit_id
    })
    == [foe]
    as "only the unit that passes the gate is drained"
}
