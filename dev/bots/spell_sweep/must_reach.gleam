//// What a swept spell must reach, read from the client's rows: the parts
//// (`answer.Part`) a press of it has to touch. The plan the server makes of the spell is never
//// read; what a row's targetFlags mean and which spell a Proxy names are the server's readings
//// (`spell_plan.aim_of`, `spell_plan.proxy_named`), so a wrong one is not seen here.
////
//// ```text
//// pressed Spell4 ─▶ its effect rows ─▶ each row: parts it calls for, or why it calls for none
////                      └ Proxy row ─▶ the child spell's rows, cast on the units the row aims at
//// ```
////
//// - **Aim** (`Spell4Effects.targetFlags`, a guess): 1 the caster, 2 the cast's target, 4 the
////   area. The pressed spell's target is the unit the press names: for a Targeted spell the
////   ally or the foe, else the caster. A child's is the unit its Proxy started it on, a guess.
//// - **The area's units** are the ally when the spell's mechanic is beneficial
////   (`Spell4TargetMechanics.flags` bit 0) and none of its own rows past the caster harms,
////   else the foe: a guess, as the server reads it.
//// - **A summoning row** (21, 98, 137) calls for a summon, not for the unit it aims at.
//// - **A Proxy row** (26, `Spell4Effects.effectType.26`) calls for what its child's rows do.
//// - **No unit is called for** by a VitalModifier row (1), whose resource the sweep does not
////   read; by a row that only marks a unit or changes its look (17, 18, 71, 76, 81, 95); by a
////   row behind a prerequisite (any prerequisite column, or a Proxy's dataBits06), which the
////   scene may not meet, other than the faction pair 30100 and 30101, one of which always
////   passes; and by a row of phaseFlags 0, whose meaning is not known.
//// - **Every other type calls for its units**, one the server does not read among them.
//// - **Not walked:** the spell a Proc casts, which waits for an event, and a spell's later taps
////   and charge stages (Spell4Thresholds).

import bots/spell_sweep/answer.{type Part, Ally, Foe, Self, Summon}
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/data/table/spell4_thresholds
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// What a press of a spell has to reach.
pub type CalledFor {
  /// Each of these parts, in the order of `answer.parts`.
  Parts(parts: List(Part))
  /// No unit.
  Nobody(why: Why)
}

/// Why a spell calls for no unit. A spell whose rows are passed over for more than one reason
/// takes the first of these that holds.
pub type Why {
  /// A row waits for a gate, or for a phase no one knows.
  OnlyGated
  /// The spell has later taps or charge stages, which the walk does not read.
  OnlyStages
  /// A row gives a resource.
  OnlyResource
  /// A row marks a unit or changes its look.
  OnlyMarks
  /// No row the walk reads names anyone.
  NoRows
}

/// Every reason, the first that holds first.
pub const reasons = [OnlyGated, OnlyStages, OnlyResource, OnlyMarks, NoRows]

/// The reason as a person reads it.
pub fn describe_why(why why: Why) -> String {
  case why {
    OnlyGated -> "only gated rows"
    OnlyStages -> "only later stages"
    OnlyResource -> "only a resource"
    OnlyMarks -> "only marks"
    NoRows -> "no row names anyone"
  }
}

/// A row the walk needs that the tables lack, or cannot read.
pub type Failure {
  NoSpellRow(spell4_id: Int)
  NoMechanics(spell4_id: Int, missing: target_mechanic.MissingRow)
  /// The row holds a targetFlags value whose meaning is not known.
  UnreadAim(effect_id: Int, target_flags: Int)
}

/// The row that stops the walk, by its table and id.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    NoSpellRow(spell4_id:) ->
      "the tables lack Spell4 " <> int.to_string(spell4_id)
    NoMechanics(spell4_id:, missing:) -> {
      let #(table, id) =
        target_mechanic.missing_targeting_row(target_mechanic.NoMechanicsRow(
          missing:,
        ))
      "the tables lack "
      <> table
      <> " "
      <> int.to_string(id)
      <> " of Spell4 "
      <> int.to_string(spell4_id)
    }
    UnreadAim(effect_id:, target_flags:) ->
      "Spell4Effects "
      <> int.to_string(effect_id)
      <> " has targetFlags "
      <> int.to_string(target_flags)
      <> ", whose meaning is not known"
  }
}

/// The rows the walk reads, grouped once for every spell.
pub opaque type Source {
  Source(
    tables: table_store.Tables,
    effects: Dict(Int, List(Spell4Effects)),
    staged: Set(Int),
  )
}

pub fn source(tables tables: table_store.Tables) -> Source {
  Source(
    tables:,
    effects: spell_plan.effects_by_spell(tables:),
    staged: spell4_thresholds.all(tables)
      |> list.map(fn(row) { row.spell4_id_parent })
      |> set.from_list,
  )
}

/// What each of these spells calls for, by its Spell4 id, or the first row that stops the walk.
pub fn of_spells(
  tables tables: table_store.Tables,
  spell4_ids spell4_ids: List(Int),
) -> Result(Dict(Int, CalledFor), Failure) {
  let source = source(tables:)
  list.try_map(spell4_ids, fn(spell4_id) {
    use called <- result.map(of_spell(source:, spell4_id:))
    #(spell4_id, called)
  })
  |> result.map(dict.from_list)
}

/// What a press of the Spell4 row `spell4_id` has to reach.
pub fn of_spell(
  source source: Source,
  spell4_id spell4_id: Int,
) -> Result(CalledFor, Failure) {
  use mechanics <- result.try(mechanics_of(source:, spell4_id:))
  let target = case target_mechanic.kind_of(mechanics.target_type) {
    target_mechanic.Targeted ->
      case target_mechanic.passes_friendly_only(flags: mechanics.flags) {
        True -> Ally
        False -> Foe
      }
    target_mechanic.Caster
    | target_mechanic.Ground
    | target_mechanic.Unread(..) -> Self
  }
  use walked <- result.map(walk(
    source:,
    casts: [#(spell4_id, target)],
    walked: Walked(seen: set.new(), called: set.new(), passed: set.new()),
  ))
  case list.filter(answer.parts, set.contains(walked.called, _)) {
    [] -> {
      let passed = case set.contains(source.staged, spell4_id) {
        True -> set.insert(walked.passed, OnlyStages)
        False -> walked.passed
      }
      Nobody(
        why: list.find(reasons, set.contains(passed, _))
        |> result.unwrap(NoRows),
      )
    }
    [_, ..] as parts -> Parts(parts:)
  }
}

/// The casts read so far, each a spell and the unit it is cast on, the parts their rows call
/// for and the reasons rows were passed over for.
type Walked {
  Walked(seen: Set(#(Int, Part)), called: Set(Part), passed: Set(Why))
}

/// Reads each cast once, so spells that start each other end.
fn walk(
  source source: Source,
  casts casts: List(#(Int, Part)),
  walked walked: Walked,
) -> Result(Walked, Failure) {
  case casts {
    [] -> Ok(walked)
    [cast, ..rest] ->
      case set.contains(walked.seen, cast) {
        True -> walk(source:, casts: rest, walked:)
        False -> {
          let #(spell4_id, target) = cast
          use mechanics <- result.try(mechanics_of(source:, spell4_id:))
          let effects = dict.get(source.effects, spell4_id) |> result.unwrap([])
          let area = area_part(flags: mechanics.flags, effects:)
          use #(walked, children) <- result.try(
            list.try_fold(
              effects,
              #(Walked(..walked, seen: set.insert(walked.seen, cast)), []),
              fn(state, effect) {
                let #(walked, children) = state
                use read <- result.map(read_row(
                  source:,
                  effect:,
                  target:,
                  area:,
                ))
                case read {
                  Calls(parts:) -> #(
                    Walked(
                      ..walked,
                      called: list.fold(parts, walked.called, set.insert),
                    ),
                    children,
                  )
                  Starts(casts:) -> #(walked, list.append(children, casts))
                  Passed(why:) -> #(
                    Walked(..walked, passed: set.insert(walked.passed, why)),
                    children,
                  )
                }
              },
            ),
          )
          walk(source:, casts: list.append(children, rest), walked:)
        }
      }
  }
}

/// The Spell4TargetMechanics row of a spell.
fn mechanics_of(source source: Source, spell4_id spell4_id: Int) {
  use row <- result.try(
    spell4.get(tables: source.tables, id: Spell4Id(spell4_id))
    |> result.replace_error(NoSpellRow(spell4_id:)),
  )
  target_mechanic.rows_of_base(
    tables: source.tables,
    base_id: Spell4BaseId(row.spell4_base_id_base_spell),
  )
  |> result.map(fn(rows) { rows.1 })
  |> result.map_error(NoMechanics(spell4_id:, missing: _))
}

/// The effect types the client's damage and crowd-control results come from: 4, and the
/// damage types of `Spell.CodeEnumSpellEffectType.damage`.
const harming_types = [4, 5, 8, 12, 33, 138]

const resource_type = 1

/// Fluff, Scale, FacilityModification, ItemVisualSwap, RavelSignal and FullScreenEffect.
const mark_types = [17, 18, 71, 76, 81, 95]

/// SummonCreature, SummonPet and SummonVanityPet.
const summon_types = [21, 98, 137]

const proxy_type = 26

/// The faction prerequisites, 30100 an Exile's and 30101 a Dominion player's
/// (`Prerequisite.prerequisiteTypeId.243`).
const faction_gates = [30_100, 30_101]

/// The unit a row of this spell that aims at the area reaches.
fn area_part(flags flags: Int, effects effects: List(Spell4Effects)) -> Part {
  let harms =
    list.any(effects, fn(effect) {
      list.contains(harming_types, effect.effect_type)
      && case spell_plan.aim_of(target_flags: effect.target_flags) {
        Ok(aim) -> spell_plan.reaches_past_caster(aim:)
        Error(Nil) -> False
      }
    })
  case target_mechanic.is_beneficial(flags:) && !harms {
    True -> Ally
    False -> Foe
  }
}

/// What the walk does with one effect row.
type Read {
  Calls(parts: List(Part))
  Starts(casts: List(#(Int, Part)))
  Passed(why: Why)
}

fn read_row(
  source source: Source,
  effect effect: Spell4Effects,
  target target: Part,
  area area: Part,
) -> Result(Read, Failure) {
  let type_ = effect.effect_type
  case
    list.contains(mark_types, type_),
    type_ == resource_type,
    gated(effect:)
  {
    True, _, _ -> Ok(Passed(why: OnlyMarks))
    False, True, _ -> Ok(Passed(why: OnlyResource))
    False, False, True -> Ok(Passed(why: OnlyGated))
    False, False, False ->
      case list.contains(summon_types, type_), type_ == proxy_type {
        True, _ -> Ok(Calls(parts: [Summon]))
        False, True -> {
          let child = spell_plan.proxy_named(tables: source.tables, effect:)
          use units <- result.map(units_of(effect:, target:, area:))
          case spell4.get(tables: source.tables, id: Spell4Id(child)) {
            Ok(_) -> Starts(casts: list.map(units, fn(unit) { #(child, unit) }))
            Error(Nil) -> Calls(parts: [])
          }
        }
        False, False -> {
          use units <- result.map(units_of(effect:, target:, area:))
          Calls(parts: units)
        }
      }
  }
}

/// The units a row aims at.
fn units_of(
  effect effect: Spell4Effects,
  target target: Part,
  area area: Part,
) -> Result(List(Part), Failure) {
  use aim <- result.map(
    spell_plan.aim_of(target_flags: effect.target_flags)
    |> result.replace_error(UnreadAim(
      effect_id: effect.id,
      target_flags: effect.target_flags,
    )),
  )
  [
    #(spell_plan.reaches_caster(aim:), Self),
    #(spell_plan.reaches_primary_target(aim:), target),
    #(spell_plan.reaches_area(aim:), area),
  ]
  |> list.key_filter(True)
}

/// Whether the row waits for something the scene may not meet.
fn gated(effect effect: Spell4Effects) -> Bool {
  let proxy_gate = case effect.effect_type == proxy_type {
    True -> effect.data_bits06
    False -> 0
  }
  effect.phase_flags == 0
  || list.any(
    [
      effect.prerequisite_id_caster_apply,
      effect.prerequisite_id_target_apply,
      effect.prerequisite_id_caster_persistence,
      effect.prerequisite_id_target_persistence,
      effect.prerequisite_id_target_suspend,
      proxy_gate,
    ],
    fn(gate) { gate != 0 && !list.contains(faction_gates, gate) },
  )
}
