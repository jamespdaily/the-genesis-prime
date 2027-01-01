//// Which damage effects of a creature's attack spell apply to a creature, by each
//// effect's caster prerequisite: the one rule the content load (the creature kind's
//// check, genesis_prime/shared/creature/creature_kind, and the spawn's attack,
//// genesis_prime/shared/creature/spawn) reads them by.
////
//// ```
//// Spell4Effects of the spell, type 8 (Damage), in order
////   a caster or target prerequisite that the world difficulty (type 143) alone fails
////                                                ─▶ left out; one it alone passes reads as none
////   no caster prerequisite                       ─▶ applies
////   a prerequisite of type 179 (the difficulty)  ─▶ applies when the creature's difficulty passes it
////   a prerequisite of any other type             ─▶ the load refuses the spell (`unevaluated`)
////   a tickTime other than 0 (a periodic effect)  ─▶ the load refuses the spell (`unevaluated`)
//// the spell's cast prerequisite (Spell4.prerequisiteIdCasterCast)
////   none, or one condition of type 15            ─▶ answered
////   any other                                    ─▶ the load refuses the spell
//// each applying damage effect's formula (`formulas`, `loadable`)
////   a finite multiplier, parameters the creature formula reads ─▶ applies
////   otherwise                                    ─▶ the load refuses the spell
//// ```
////
//// - **Type 179** compares the unit's difficulty with the condition's object id,
////   unsigned: 1 equal, 2 not equal, 3 above, 4 at least, 5 below, 6 at most
////   (`0x14049eeb0`, decoded and checked by genesis_prime/shared/quest/prerequisite). A
////   creature's difficulty is its Creature2 row's (`0x14045ba40`).
//// - **Type 143** compares the world difficulty the client was told, which the server tells as
////   Normal (`0x14049ef70`, `prerequisite.world_difficulty`). Dungeon bosses' spells pair a
////   Normal row with a Veteran row in either apply column (`Spell4Effects.88849`, `.186649`), so
////   it is read in both, on damage rows and on state rows, also beside other conditions and in a
////   nested row (`Spell4Effects.178565`, `.158937`): one Veteran condition of a gate that needs
////   all of its own fails it. What the world does not decide of a target prerequisite on a
////   damage row is not read, bar a boss's facing gate (`facing_gate`) and a gate on the target's
////   own movement (`movement_gates`): the row strikes every target.
//// - **A kit** (`Kit`: a boss's, or an ordinary creature's parent spell,
////   genesis_prime/shared/creature/parent_spell) casts its spell without the rows the server has no meaning
////   for (`left_out`): RavelSignal, FacilityModification (71) and SpellForceRemove rows,
////   a state row with a durationTime of 0 and a forced move on a struck player. Its Fluff rows
////   are kept as a time alone (`holds_ms`), and its Proxy rows start its child casts
////   (`proxies`): on the caster (targetFlags 1), on each struck unit (4) or at the cast's
////   target (2), where alone a tickTime starts one at every tick
////   (`Spell4Effects.effectType.26.periodic`), bar the children left out by name. A child may
////   start children, and those may start none; a spell that names itself or a spell above it is
////   refused. An ordinary creature's other special is refused for all of these.
//// - **A boss's gate on a spell it never casts** is decided at load: "under a cast" (type 15)
////   and "holds an effect" (type 102) of a spell that neither its kit nor a child its kit casts
////   in a Normal world puts on anyone.
//// - **A boss's delay row that does not name the cast's last go** is left out: the hold after
////   a cast comes from the rows of its last go alone.
//// - **One condition is read.** Prerequisite rows hold three; a row that keeps
////   a second condition (the client keeps those before the first of type 0,
////   `0x1404a5190`) is not evaluated, and the load refuses it as an unevaluated type.
//// - **No spend.** A spell whose Spell4 row holds an innate cost EMM id spends and
////   chooses its effects by the points spent (genesis_prime/shared/spell/spend), which a
////   creature's attack has none of, so the load refuses it
////   (`Spell4.innateCostEMMId0`).
//// - **The formula** is read for a creature's difficulty (`loadable`): an
////   auto-attack or special row whose formula names a parameter the creature formula does
////   not read (`damage.creature_unread`) is refused at the kind load, which the spawn load
////   would otherwise refuse later, and the spawn load takes the same rule (`formulas`).
//// - **The client applies no effect itself**: the server names the effect in
////   0x7f4, so the server follows the table's prerequisite (`Spell4Effects.184741`).

import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{
  type Spell4Id, PrerequisiteId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/spell4.{type Spell4}
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/quest/prerequisite as game_prerequisite
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/spell/telegraph_entries
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The prerequisite type of the unit's difficulty (`0x14049eeb0`).
const difficulty_type = 179

/// The children no boss casts, each for an effect no creature's strike carries: Tugga's
/// Burning (63270, periodic damage) and the debuff of Gruh'ar's Debilitating Barrage (41853,
/// property modifiers).
const children_left_out = [63_270, 41_853]

/// The most metres of a move measured from the caster that is taken as no move, rounded as
/// the row holds it: Spell4Effects 124849 and 124862 (Spell4 52719) and 137398 (Spell4 57585)
/// hold 0.001 m. A guess: the client would hold the unit for the row's time.
const still_within_m = 0.001

/// Which rows of a creature's cast the load may leave out.
pub type Reading {
  /// An ordinary creature's special or auto-attack: every row is carried or refuses the spell.
  Ordinary
  /// A spell of a boss's kit (genesis_prime/shared/creature/boss_ability), or the parent an
  /// ordinary creature's special is cast through (genesis_prime/shared/creature/parent_spell);
  /// `casts` are the Spell4s of the kit.
  Kit(casts: List(Int))
}

/// Why a damage effect's caster prerequisite is not one the server evaluates.
pub type Unevaluated {
  /// The prerequisite row is missing from the client's table.
  NoPrerequisiteRow(spell4_effects_id: Int, prerequisite_id: Int)
  /// The prerequisite's condition is of a type other than 179, or it holds more
  /// than one condition.
  OtherType(spell4_effects_id: Int, prerequisite_id: Int, type_id: Int)
  /// The prerequisite nests itself through the rows it nests (type 11): the ids from the
  /// named row to the one that repeats.
  NestedCycle(spell4_effects_id: Int, path: List(Int))
  /// The prerequisite nests a row with a type 108 condition naming a PositionalRequirement
  /// row the client's table lacks.
  NoPositionalRequirementRow(
    spell4_effects_id: Int,
    positional_requirement_id: Int,
  )
  /// The prerequisite nests a row with a quest condition (types 6, 68, 43 and 22 to 36)
  /// whose quest has an objective slot naming a QuestObjective row the client's table
  /// lacks.
  NoQuestObjectiveRow(spell4_effects_id: Int, objective_id: Int)
  /// The prerequisite nests a row with a type 19 condition naming a TradeskillTier row the
  /// client's table lacks.
  NoTradeskillTierRow(spell4_effects_id: Int, tradeskill_tier_id: Int)
  /// The prerequisite nests a row with a type 245 condition whose DyeColorRamp row or unlock
  /// entry the client's table lacks: `reason` is the load's own sentence.
  NoDyeRow(spell4_effects_id: Int, reason: String)
  /// The damage effect holds a tickTime, so it strikes every tick for its duration
  /// (`Spell4Effects.tickTime`), which a creature's attack, one blow per effect, does
  /// not do.
  PeriodicDamage(spell4_effects_id: Int, tick_ms: Int)
  /// The spell's Spell4 row holds an innate cost EMM id, which would choose its
  /// damage effects by points a creature's attack does not spend.
  SpendsByEmmId(spell4_id: Int, emm_id: Int)
  /// The spell's caster cast prerequisite (`Spell4.prerequisiteIdCasterCast`) is a row the
  /// client's table lacks, holds a condition of a type other than 15 (a unit that is the
  /// target of a live cast, the one the charge's own cast answers), or holds more than one.
  CastPrerequisiteNotAnswered(
    spell4_id: Int,
    prerequisite_id: Int,
    type_id: Int,
  )
  /// A damage effect's formula names a parameter the creature formula does not read
  /// (genesis_prime/shared/combat/damage `creature_unread`): the type of the first it does not.
  FormulaNotRead(spell4_effects_id: Int, parameter_kind: Int)
  /// A damage effect's multiplier, dataBits00 read as a 32-bit float, is not finite
  /// (genesis_prime/shared/combat/damage `formula_of`).
  MultiplierNotFinite(spell4_effects_id: Int, bits: Int)
  /// The special's Spell4 has no row in the client's table.
  NoSpellRow(spell4_id: Int)
  /// The special is a Channeled cast whose last pulse falls before its channelMaxTime, where the
  /// client's cast ends; the creature's round writes its 0x7fe after the last go and has no
  /// later finish. A field (ChanneledField) has one.
  ChannelEndsAfterItsLastPulse(
    spell4_id: Int,
    max_time_ms: Int,
    last_pulse_ms: Int,
  )
  /// The special is a field (ChanneledField) with no area row, so it has no ground to lie on.
  FieldWithNoArea(spell4_id: Int)
  /// The special is a field (ChanneledField) whose Proxy row starts Spell4 `child_id` at the
  /// cast's target (targetFlags 2): the field's target is the unit it lies on, which ends with
  /// the field, and no rule is read for a child cast there.
  FieldStartsAtTarget(spell4_id: Int, child_id: Int)
  /// The special's Spell4 names a target conditions row (`spell4CCConditionsIdTarget`) whose
  /// ccStateMask names states: a target that holds one refuses the cast
  /// (`CheckSpellCCConditions`, `0x1403b2c40`), and no creature special learns the states its
  /// target holds. A row that masks nothing refuses nothing and is no refusal.
  TargetStatesNotRead(spell4_id: Int, conditions_id: Int, mask: Int)
  /// The special's Spell4 names a target conditions row the client's Spell4CCConditions
  /// table lacks.
  NoTargetConditionsRow(spell4_id: Int, conditions_id: Int)
  /// The plan cannot read the special (genesis_prime/shared/spell/spell_plan `spell_alone`).
  NotPlanned(spell4_id: Int, error: spell_plan.PlanError)
  /// The special has no go time: a spell held until its release.
  NoGo(spell4_id: Int)
  /// The special's go times (milliseconds from the cast's start) do not rise.
  GosDoNotRise(spell4_id: Int, times_ms: List(Int))
  /// No damage row, state row or move of the creature itself names a go, so the cast does
  /// nothing.
  NoStrikePhase(spell4_id: Int)
  /// Every go the special's damage rows and state rows name has no hit row drawn at its time, so
  /// the cast strikes nobody whatever creature casts it.
  NoGoCanStrike(spell4_id: Int)
  /// An effect row of the special is of a type other than damage (8), crowd-control state (4),
  /// forced move (3) and NpcExecutionDelay (35).
  OtherEffectType(spell4_effects_id: Int, effect_type: Int)
  /// The special has no area row, so its telegraph selects nobody, and it is not a cast that
  /// strikes its own target alone (`not_aimed` says what it lacks).
  NoAreaRow(spell4_id: Int, not_aimed: NotAimed)
  /// The special's area cannot be read from the tables.
  AreaNotRead(spell4_id: Int, error: spell_area.AreaError)
  /// An NpcExecutionDelay row the plan does not apply: aimed at a unit other than the caster,
  /// with no duration, or selected by no phase.
  DelayNotApplied(spell4_effects_id: Int)
  /// An NpcExecutionDelay row that names a go other than the cast's last.
  DelayNamesAnotherGo(spell4_effects_id: Int, gos: List(Int), last_go: Int)
  /// An NpcExecutionDelay row behind a prerequisite, which no rule reads for a delay.
  DelayBehindPrerequisite(spell4_effects_id: Int, prerequisite_id: Int)
  /// A crowd-control state row (type 4), or a forced-move row (type 3), that a special's
  /// strike does not carry onto a player, for the reason `why`.
  StateRowRefused(spell4_effects_id: Int, why: StateRefusal)
  /// A Proxy row (type 26) of a boss's cast that starts no child, for the reason `why`.
  ProxyNotCast(spell4_effects_id: Int, why: ProxyRefusal)
  /// The spell's area prerequisite (`Spell4.prerequisiteIdAoeTarget`) is one the server does
  /// not read.
  AreaGateNotRead(spell4_id: Int, prerequisite_id: Int)
  /// The damage rows that name go `go` of a boss's cast do not share one facing gate, and a go
  /// holds one for all its blows (`creature_combat.GoStrike.faced`).
  GoOfSeveralGates(spell4_id: Int, go: Int)
  /// A gate of a boss's spell asks whether a unit holds an effect (type 102) whose
  /// Spell4Effects row the client's table lacks.
  NoHeldEffectRow(spell4_id: Int, prerequisite_id: Int, effect_id: Int)
}

/// Why a kit's Proxy row is refused.
pub type ProxyRefusal {
  /// The row holds a tickTime, so it starts its child every tick, which is read only for a
  /// child at the cast's target (targetFlags 2) whose durationTime holds a tick.
  ProxyRepeats(tick_ms: Int)
  /// The row's targetFlags is none of 1 (the caster), 2 (the cast's target) and 4 (each
  /// struck unit).
  ProxyTargetsNotRead(target_flags: Int)
  /// The child holds a Proxy row of its own, row `spell4_effects_id`, and is itself a child
  /// of a child, or a spell above it in its chain.
  ChildStartsChild(spell4_effects_id: Int)
  /// The load does not take the child `spell4_id`, for the reason `error`.
  ChildNotTaken(spell4_id: Int, error: Unevaluated)
  /// The row's apply prerequisite is one the server does not judge: a facing gate on the
  /// struck unit is the only one it reads.
  ProxyGateNotRead(prerequisite_id: Int)
}

/// Why a state or forced-move row of a special is not carried onto a player: the decisions
/// of the load, one each.
pub type StateRefusal {
  /// The row's targetFlags is 0 or has bit 8 or above, which no aim reads
  /// (genesis_prime/shared/spell/spell_plan `aim_of`): the strike carries only the aims the
  /// plan reads.
  StateAimNotRead(target_flags: Int)
  /// The row's targetFlags has bit 1: the state is aimed at a unit the strike does not name.
  StateAimedElsewhere
  /// The row's flags have bit 2: the state lasts until its cast's effects end, and a
  /// creature's strike has no node for it on the player.
  StateUntilRemoved
  /// The row is behind a prerequisite the strike's gates do not carry for a player.
  StateBehindPrerequisite(prerequisite_id: Int)
  /// The row's delayTime is above 0: the client never applies a state whose go effect has a
  /// delay (`opcode.0x87f.effect_delay`).
  StateDelayed(delay_ms: Int)
  /// The row's durationTime is 0: the client holds the state until the server ends it, and
  /// the server has not chosen when a creature's state of this kind ends.
  StateWithoutDuration
  /// The state is Tether (19) or PositionSwitch (20): no client rule for it is read.
  StateNotRead(state: Int)
  /// A forced-move row (type 3) aimed at the caster and at others (targetFlags 3, 5 or 7):
  /// the strike carries no move of the creature itself beside a strike on others.
  MoveAimedAtCasterAndOthers
  /// A move of the creature itself whose row holds no move (genesis_prime/shared/combat/
  /// forced_move `of_row`).
  MoveRowNotRead(error: forced_move.RowError)
  /// A move of the creature itself measured from the caster (dataBits05 bit 1) with a
  /// distance above 0.001 m: its direction would be the row's dataBits07, which is not read.
  MoveReferredToCaster
  /// A second move of the creature itself that names go `go`.
  SecondMoveInGo(go: Int)
}

const strike_effects_key: table_store.DerivedKey(Dict(Int, List(Spell4Effects))) =
  table_store.DerivedKey("CreatureStrikeEffects")

/// The damage (type 8), crowd-control state (type 4) and forced-move (type 3) effects of each
/// spell, in the order they take effect (`Spell4Effects.orderIndex`, then the row id), as a
/// value the tables' load builds once (genesis_prime/data/table/loader/store `derived`): the
/// content load asks for them once for every spell of every creature, and the table holds one
/// row per effect of every spell. The rows are the plan's (`spell_plan.effects_by_spell`), so a
/// special's strike names the pulses the plan's rows name.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: strike_effects_key, build: fn(tables) {
    Ok(
      spell_plan.effects_by_spell(tables:)
      |> dict.map_values(fn(_, effects) {
        list.filter(effects, fn(effect) {
          let kind = effect_kind.kind_of(effect.effect_type)
          kind == effect_kind.Damage
          || kind == effect_kind.CrowdControl
          || kind == effect_kind.ForcedMove
        })
      })
      |> dict.filter(fn(_, effects) { effects != [] }),
    )
  })
}

/// The effects of the spell that a strike reads, in the order they take effect, from the value
/// the tables' load built.
fn strike_effects(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> List(Spell4Effects) {
  table_store.derived(tables:, key: strike_effects_key)
  |> dict.get(spell4_id)
  |> result.unwrap([])
}

/// The area rows of the spell among its strike rows (`spell_plan.area_effects`), the only
/// rows a creature's go lists on a unit it strikes.
pub fn area_effects(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Set(Int) {
  spell_plan.area_effects(effects: strike_effects(tables:, spell4_id:))
}

/// The damage effects (type 8) of the spell, in the order they take effect, from the value
/// the tables' load built.
pub fn damage_effects(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> List(Spell4Effects) {
  strike_effects(tables:, spell4_id:)
  |> list.filter(fn(effect) {
    effect_kind.kind_of(effect.effect_type) == effect_kind.Damage
  })
}

/// The prerequisite type of a unit that is the target of a live cast
/// (`shared/quest/prerequisite`, TargetOfLiveCast): the one cast prerequisite a creature's
/// attack answers, since a charge is itself such a cast.
const target_of_live_cast_type = 15

/// A cast prerequisite of the spell's Spell4 row that holds one condition of type 15, or
/// none; `Ok(Nil)` for a spell with no Spell4 row.
fn answers_its_cast_prerequisite(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(Nil, Unevaluated) {
  case spell4.get(tables:, id: Spell4Id(spell4_id)) {
    Error(Nil) -> Ok(Nil)
    Ok(row) ->
      case row.prerequisite_id_caster_cast {
        0 -> Ok(Nil)
        id ->
          case prerequisite.get(tables, PrerequisiteId(id)) {
            Error(Nil) ->
              Error(CastPrerequisiteNotAnswered(
                spell4_id:,
                prerequisite_id: id,
                type_id: 0,
              ))
            Ok(prerequisite_row) ->
              case game_prerequisite.condition_types(row: prerequisite_row) {
                [type_id] if type_id == target_of_live_cast_type -> Ok(Nil)
                [type_id, ..] ->
                  Error(CastPrerequisiteNotAnswered(
                    spell4_id:,
                    prerequisite_id: id,
                    type_id:,
                  ))
                [] ->
                  Error(CastPrerequisiteNotAnswered(
                    spell4_id:,
                    prerequisite_id: id,
                    type_id: 0,
                  ))
              }
          }
      }
  }
}

/// An innate cost EMM id of the spell's Spell4 row, a spend a creature's attack
/// cannot make; `Ok(Nil)` for a spell with none or with no Spell4 row.
fn spends_nothing(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(Nil, Unevaluated) {
  case spell4.get(tables:, id: Spell4Id(spell4_id)) {
    Error(Nil) -> Ok(Nil)
    Ok(row) ->
      case
        list.find(
          [row.innate_cost_emm_id0, row.innate_cost_emm_id1],
          fn(emm_id) { emm_id != 0 },
        )
      {
        Ok(emm_id) -> Error(SpendsByEmmId(spell4_id:, emm_id:))
        Error(Nil) -> Ok(Nil)
      }
  }
}

/// The first reason the spell is not one the server applies to a creature: an
/// innate cost EMM id, or a damage effect whose caster prerequisite it does not
/// evaluate; `Ok(Nil)` when there is none.
pub fn evaluated(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(Nil, Unevaluated) {
  use Nil <- result.try(spends_nothing(tables:, spell4_id:))
  use Nil <- result.try(answers_its_cast_prerequisite(tables:, spell4_id:))
  damage_effects_here(tables:, spell4_id:)
  |> list.try_each(fn(effect) {
    use Nil <- result.try(strikes_once(effect:))
    condition(tables:, effect:) |> result.replace(Nil)
  })
}

/// The first reason the spell is not one the creature's fight can cast as a special, or
/// `Ok(Nil)`: the attack rule evaluates it (`evaluated`); its target conditions row, if it names
/// one, masks no state (`crowd_control.mask_of`: a row that masks nothing refuses no target, and
/// a row the table lacks is refused by its id); the
/// plan reads it, and a channel is one the round can carry (`channel_carried`); its damage
/// rows, state rows or moves of the creature itself name at least one go (`strike_gos_named`);
/// it holds rows of damage (8), state (4), forced move (3) and NpcExecutionDelay (35) alone,
/// each state and move row one a strike carries (`states_named`); its area and the hit shapes
/// of each go read (`spell_area.hit_shapes_by_go`), one of its strike gos having a hit shape;
/// each move of the creature itself one the fight carries out (`move_named`); and each delay
/// row aims at the caster alone with a duration, names the cast's last go alone and sits behind
/// no prerequisite (a boss's row that does not name the last go is left out). The rows that are
/// not cast (`cast_rows`) are not checked.
/// `sources` are the plan's rows (`spell_plan.sources_of`), grouped once by the load.
pub fn special_checked(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  reading reading: Reading,
) -> Result(Nil, Unevaluated) {
  checked(
    tables:,
    sources:,
    spell4_id:,
    reading: with_children(tables:, sources:, reading:),
    above: [],
  )
}

/// `special_checked` of a spell, or of a child of a kit: `above` are the spells that start it,
/// its parent first. A child reads no target conditions mask.
fn checked(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  reading reading: Reading,
  above above: List(Int),
) -> Result(Nil, Unevaluated) {
  use row <- result.try(
    spell4.get(tables:, id: Spell4Id(spell4_id))
    |> result.replace_error(NoSpellRow(spell4_id:)),
  )
  use Nil <- result.try(evaluated(tables:, spell4_id:))
  use Nil <- result.try(held_effects_read(
    tables:,
    sources:,
    spell: row,
    reading:,
  ))
  let child = above != []
  use Nil <- result.try(case reads_mask(tables:, spell: row, reading:, child:) {
    True -> masks_nothing(tables:, spell: row)
    False -> Ok(Nil)
  })
  use _ <- result.try(leaves_out(tables:, spell4_id:, reading:))
  use spell <- result.try(
    creature_spell(
      tables:,
      sources: planned_sources(tables:, sources:, spell4_id:, reading:),
      spell4_id:,
    )
    |> result.map_error(fn(error) { NotPlanned(spell4_id:, error:) }),
  )
  let times_ms = spell_plan.go_times_ms(spell:)
  use Nil <- result.try(gos_rise(spell4_id:, times_ms:))
  use Nil <- result.try(channel_carried(
    spell4_id:,
    spell:,
    times_ms:,
    has_area: row.spell4_aoe_target_constraints_id != 0,
  ))
  let go_count = list.length(times_ms)
  use #(started, left_out) <- result.try(proxies_below(
    tables:,
    sources:,
    spell4_id:,
    reading:,
    above:,
  ))
  let at_target =
    list.find(started, fn(child) { child.on == creature_combat.OnTarget })
  let is_field = spell.method == spell_plan.ChanneledField
  use Nil <- result.try(case is_field, at_target {
    True, Ok(child) ->
      Error(FieldStartsAtTarget(spell4_id:, child_id: child.spell4_id))
    True, Error(Nil) | False, _ -> Ok(Nil)
  })
  // A Proxy row that starts no child (`proxies`) is nothing the cast does.
  let effects =
    cast_rows(
      tables:,
      effects: spell_plan.effects_of(sources:, spell4_id:),
      reading:,
    )
    |> list.filter(fn(effect) { !list.contains(left_out, effect.id) })
  use Nil <- result.try(strike_gos_named(
    spell4_id:,
    effects:,
    go_count:,
    reading:,
  ))
  use Nil <- result.try(only_strike_and_delay(effects:, reading:))
  use Nil <- result.try(
    list.try_each(spell_plan.go_numbers(go_count:), fn(go) {
      use _ <- result.try(states_named(tables:, spell4_id:, go:, reading:))
      move_named(tables:, spell4_id:, go:) |> result.replace(Nil)
    }),
  )
  use Nil <- result.try(one_gate_a_go(
    tables:,
    spell4_id:,
    effects:,
    go_count:,
    reading:,
  ))
  use Nil <- result.try(area_read(tables:, spell: row, times_ms:, effects:))
  delays_checked(sources:, tables:, spell4_id:, effects:, go_count:, reading:)
}

/// The damage rows that name a go of a boss's cast share one facing gate or have none:
/// `GoOfSeveralGates` otherwise. An ordinary creature's facing gates are not read.
fn one_gate_a_go(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  effects effects: List(Spell4Effects),
  go_count go_count: Int,
  reading reading: Reading,
) -> Result(Nil, Unevaluated) {
  use <- bool.guard(when: reading == Ordinary, return: Ok(Nil))
  use go <- list.try_each(spell_plan.go_numbers(go_count:))
  let gates =
    list.filter(effects, fn(effect) {
      effect_kind.kind_of(effect.effect_type) == effect_kind.Damage
      && spell_effect.names_phase(phase_flags: effect.phase_flags, phase: go)
    })
    |> list.map(fn(effect) {
      facing_gate(tables:, prerequisite_id: effect.prerequisite_id_target_apply)
    })
    |> list.unique
  case gates {
    [] | [_] -> Ok(Nil)
    [_, _, ..] -> Error(GoOfSeveralGates(spell4_id:, go:))
  }
}

/// Each effect a gate of a boss's spell asks about (type 102), on the apply columns of its rows
/// or on its area prerequisite, has its Spell4Effects row, which names the spell that puts it
/// (`verdict_of_no_cast`).
fn held_effects_read(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell spell: Spell4,
  reading reading: Reading,
) -> Result(Nil, Unevaluated) {
  use <- bool.guard(when: reading == Ordinary, return: Ok(Nil))
  let gates =
    spell_plan.effects_of(sources:, spell4_id: spell.id)
    |> list.flat_map(fn(effect) {
      [effect.prerequisite_id_caster_apply, effect.prerequisite_id_target_apply]
    })
    |> list.prepend(spell.prerequisite_id_aoe_target)
  use prerequisite_id <- list.try_each(gates)
  case prerequisite.get(tables, PrerequisiteId(prerequisite_id)) {
    Error(Nil) -> Ok(Nil)
    Ok(row) ->
      list.try_each(game_prerequisite.held_effect_ids(row:), fn(effect_id) {
        spell4_effects.get(tables, Spell4EffectsId(effect_id))
        |> result.replace(Nil)
        |> result.replace_error(NoHeldEffectRow(
          spell4_id: spell.id,
          prerequisite_id:,
          effect_id:,
        ))
      })
  }
}

/// Whether the spell's target conditions row is read: always for an ordinary creature; for a
/// boss's own cast only when its targeting kind needs a unit to cast at (1, 3, 5 and 8), since
/// the client reads the row only at a player's press (`cast.cc_state_lands`,
/// `Spell4.spell4CCConditionsIdTarget.creature_cast`), and never for a child.
fn reads_mask(
  tables tables: table_store.Tables,
  spell spell: Spell4,
  reading reading: Reading,
  child child: Bool,
) -> Bool {
  case reading {
    Ordinary -> True
    Kit(..) ->
      !child
      && case targeting_kind(tables:, spell:) {
        Ok(kind) -> list.contains(unit_targeting_kinds, kind)
        Error(Nil) -> True
      }
  }
}

/// The targeting kinds that cast at a unit (`Spell4TargetMechanics.targetType`).
const unit_targeting_kinds = [1, 3, 5, 8]

fn targeting_kind(
  tables tables: table_store.Tables,
  spell spell: Spell4,
) -> Result(Int, Nil) {
  target_mechanic.rows_of_base(
    tables:,
    base_id: spell4.spell4_base_id_base_spell(spell),
  )
  |> result.map(fn(rows) { { rows.1 }.target_type })
  |> result.replace_error(Nil)
}

fn masks_nothing(
  tables tables: table_store.Tables,
  spell spell: Spell4,
) -> Result(Nil, Unevaluated) {
  let spell4_id = spell.id
  let conditions_id = spell.spell4_cc_conditions_id_target
  case crowd_control.mask_of(tables:, id: conditions_id) {
    Error(Nil) -> Error(NoTargetConditionsRow(spell4_id:, conditions_id:))
    Ok(0) -> Ok(Nil)
    Ok(mask) -> Error(TargetStatesNotRead(spell4_id:, conditions_id:, mask:))
  }
}

/// The reading with the children the kit's spells cast in a Normal world, and theirs, among
/// the spells it casts: not one a Veteran world's Proxy row names alone, nor one left out by
/// name.
pub fn with_children(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  reading reading: Reading,
) -> Reading {
  case reading {
    Ordinary -> Ordinary
    Kit(casts:) ->
      Kit(casts: descended(tables:, sources:, found: casts, next: casts))
  }
}

/// `found` with each child the spells of `next` cast, and each child of those, once each.
fn descended(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  found found: List(Int),
  next next: List(Int),
) -> List(Int) {
  case next {
    [] -> found
    [spell4_id, ..rest] -> {
      let new =
        proxy_rows(sources:, spell4_id:)
        |> list.filter_map(in_this_world(tables:, effect: _))
        |> list.map(spell_plan.proxy_named(tables:, effect: _))
        |> list.unique
        |> list.filter(fn(child) {
          !list.contains(children_left_out, child)
          && !list.contains(found, child)
        })
      descended(
        tables:,
        sources:,
        found: list.append(found, new),
        next: list.append(rest, new),
      )
    }
  }
}

fn proxy_rows(
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
) -> List(Spell4Effects) {
  spell_plan.effects_of(sources:, spell4_id:)
  |> list.filter(is_proxy)
}

fn is_proxy(effect effect: Spell4Effects) -> Bool {
  effect_kind.kind_of(effect.effect_type) == effect_kind.Proxy
}

/// The rows a creature's cast is planned from: all of them for an ordinary creature; for a
/// boss's cast the rows it is cast with (`cast_rows`) bar the Proxy rows, which the creature
/// reading takes itself (`proxies`), so that no child is planned as a player's cast is.
pub fn planned_sources(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  reading reading: Reading,
) -> spell_plan.Sources {
  case reading {
    Ordinary -> sources
    Kit(..) ->
      spell_plan.only_rows(
        sources:,
        spell4_id:,
        rows: cast_rows(
          tables:,
          effects: spell_plan.effects_of(sources:, spell4_id:),
          reading:,
        )
          |> list.filter(fn(effect) { !is_proxy(effect:) }),
      )
  }
}

/// A child cast a Proxy row of a boss's spell starts.
pub type Proxy {
  Proxy(
    spell4_id: Int,
    /// How long after the go each cast of the child is made, rising: the row's delayTime, or,
    /// for a row with a tickTime, one cast a tick for its durationTime.
    delays_ms: List(Int),
    /// On whom: the boss (targetFlags 1), each unit the go strikes (4) or the cast's target (2).
    on: creature_combat.ChildOn,
    /// The gos that name the row.
    phase_flags: Int,
  )
}

/// The children a creature's spell starts, in its Proxy rows' order, and the ids of the Proxy
/// rows it starts nothing by: a row a gate fails, one whose child is left out by name
/// (`children_left_out`) and one whose child holds no row to apply.
/// Any other Proxy row of a boss's spell starts its child or refuses the spell. An ordinary
/// creature's spell starts none, and a Proxy row refuses it elsewhere (`special_checked`).
pub fn proxies(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  reading reading: Reading,
) -> Result(#(List(Proxy), List(Int)), Unevaluated) {
  proxies_below(tables:, sources:, spell4_id:, reading:, above: [])
}

/// `proxies` of a spell that the spells of `above` start, its parent first.
fn proxies_below(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  reading reading: Reading,
  above above: List(Int),
) -> Result(#(List(Proxy), List(Int)), Unevaluated) {
  use <- bool.guard(when: reading == Ordinary, return: Ok(#([], [])))
  let reading = with_children(tables:, sources:, reading:)
  let rows = proxy_rows(sources:, spell4_id:)
  list.try_fold(rows, #([], []), fn(found, row) {
    let #(started, left) = found
    let left_out = #(started, [row.id, ..left])
    case cast_rows(tables:, effects: [row], reading:) {
      [] -> Ok(left_out)
      [effect, ..] -> {
        let child_id = spell_plan.proxy_named(tables:, effect:)
        let child_rows =
          cast_rows(
            tables:,
            effects: spell_plan.effects_of(sources:, spell4_id: child_id),
            reading:,
          )
        case child_rows, list.contains(children_left_out, child_id) {
          [], _ | _, True -> Ok(left_out)
          _, False -> {
            use proxy <- result.map(
              proxy_read(
                tables:,
                sources:,
                effect:,
                child_id:,
                child_rows:,
                reading:,
                chain: [spell4_id, ..above],
              ),
            )
            #([proxy, ..started], left)
          }
        }
      }
    }
  })
  |> result.map(fn(found) { #(list.reverse(found.0), list.reverse(found.1)) })
}

/// The refusal of a Proxy row that starts no child the server casts.
fn not_cast(
  effect effect: Spell4Effects,
  why why: ProxyRefusal,
) -> Result(a, Unevaluated) {
  Error(ProxyNotCast(spell4_effects_id: effect.id, why:))
}

/// The child a Proxy row that is cast starts, or why it refuses the spell.
fn proxy_read(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  effect effect: Spell4Effects,
  child_id child_id: Int,
  child_rows child_rows: List(Spell4Effects),
  reading reading: Reading,
  chain chain: List(Int),
) -> Result(Proxy, Unevaluated) {
  use on <- result.try(case effect.target_flags {
    1 -> Ok(creature_combat.OnBoss)
    2 -> Ok(creature_combat.OnTarget)
    4 -> Ok(creature_combat.OnEachStruck(faced: None))
    target_flags -> not_cast(effect, ProxyTargetsNotRead(target_flags:))
  })
  use delays_ms <- result.try(delays_of(effect:, on:))
  // A column a Normal world decides is 0 by now (`cast_rows`): what is left is a gate on the
  // struck unit, read only when it is a facing gate.
  use on <- result.try(
    case
      effect.prerequisite_id_caster_apply,
      effect.prerequisite_id_target_apply
    {
      0, 0 -> Ok(on)
      0, prerequisite_id ->
        case on, facing_gate(tables:, prerequisite_id:) {
          creature_combat.OnEachStruck(..), Ok(gate) ->
            Ok(creature_combat.OnEachStruck(faced: Some(gate)))
          creature_combat.OnEachStruck(..), Error(Nil)
          | creature_combat.OnBoss, _
          | creature_combat.OnTarget, _
          -> not_cast(effect, ProxyGateNotRead(prerequisite_id:))
        }
      prerequisite_id, _ -> not_cast(effect, ProxyGateNotRead(prerequisite_id:))
    },
  )
  // `chain` is the spell that holds the row and the spells above it: with one above, the
  // child is a child of a child and may start none.
  let may_start = list.length(chain) < 2 && !list.contains(chain, child_id)
  case list.find(child_rows, is_proxy) {
    Ok(grandchild) if !may_start ->
      not_cast(effect, ChildStartsChild(spell4_effects_id: grandchild.id))
    Ok(_) | Error(Nil) ->
      case
        checked(tables:, sources:, spell4_id: child_id, reading:, above: chain)
      {
        Error(error) ->
          not_cast(effect, ChildNotTaken(spell4_id: child_id, error:))
        Ok(Nil) ->
          Ok(Proxy(
            spell4_id: child_id,
            delays_ms:,
            on:,
            phase_flags: effect.phase_flags,
          ))
      }
  }
}

/// The delays after a go at which a Proxy row casts its child (`Proxy.delays_ms`): a row
/// with a tickTime casts it at delayTime plus each tick its durationTime holds
/// (`Spell4Effects.effectType.26.periodic`), which is read for a child at the cast's target
/// alone.
fn delays_of(
  effect effect: Spell4Effects,
  on on: creature_combat.ChildOn,
) -> Result(List(Int), Unevaluated) {
  let tick_ms = effect.tick_time
  use <- bool.guard(when: tick_ms == 0, return: Ok([effect.delay_time]))
  let repeats =
    on == creature_combat.OnTarget
    && tick_ms > 0
    && effect.duration_time >= tick_ms
  use <- bool.lazy_guard(when: !repeats, return: fn() {
    not_cast(effect, ProxyRepeats(tick_ms:))
  })
  Ok(
    int.range(
      from: effect.duration_time / tick_ms,
      to: 0,
      with: [],
      run: fn(delays, tick) { [effect.delay_time + tick * tick_ms, ..delays] },
    ),
  )
}

/// The prerequisite when it is a facing gate: a PositionalRequirement (type 108) alone or
/// with the world difficulty, which a Normal world does not fail.
pub fn facing_gate(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
) -> Result(game_prerequisite.Prerequisite, Nil) {
  gate_where(tables:, prerequisite_id:, asks: fn(row) {
    let types = game_prerequisite.condition_types(row:)
    list.contains(types, facing_type)
    && list.all(types, fn(type_id) {
      type_id == facing_type || type_id == world_difficulty_type
    })
  })
  |> result.map(fn(found) { found.1 })
}

/// The gates of these damage rows that a struck player checks against its own movement state as
/// the strike lands: each row's target apply prerequisite that asks for that state and nothing
/// else of the player (`prerequisite.asks_movement_alone`), as Seismic Tremor's row 75900 asks
/// that the player is not in a jump (Prerequisite 12848). By the row's Spell4Effects id.
pub fn movement_gates(
  tables tables: table_store.Tables,
  effects effects: List(Spell4Effects),
) -> Dict(Int, game_prerequisite.Prerequisite) {
  list.filter_map(effects, fn(effect) {
    use #(_, gate) <- result.try(
      gate_where(
        tables:,
        prerequisite_id: effect.prerequisite_id_target_apply,
        asks: fn(_) { True },
      ),
    )
    case game_prerequisite.asks_movement_alone(prerequisite: gate) {
      True -> Ok(#(effect.id, gate))
      False -> Error(Nil)
    }
  })
  |> dict.from_list
}

/// The prerequisite's row and the gate loaded from it, when the row is one `asks` takes.
fn gate_where(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
  asks asks: fn(prerequisite.Prerequisite) -> Bool,
) -> Result(#(prerequisite.Prerequisite, game_prerequisite.Prerequisite), Nil) {
  let id = PrerequisiteId(prerequisite_id)
  use row <- result.try(prerequisite.get(tables, id))
  use <- bool.guard(when: !asks(row), return: Error(Nil))
  game_prerequisite.load(id:, lookups: game_prerequisite.lookups_of(tables:))
  |> result.map(fn(gate) { #(row, gate) })
  |> result.replace_error(Nil)
}

/// The prerequisite types of a facing arc and of the world difficulty.
const facing_type = 108

const world_difficulty_type = 143

/// The Spell4s a unit must not be under to be struck by the spell, as its area prerequisite
/// (`Spell4.prerequisiteIdAoeTarget`) says for a boss's cast: "not under a cast" is kept by the
/// fight, "is a player" passes, "holds no effect" of a spell the boss never casts passes, and
/// any other refuses the spell. An ordinary creature's area prerequisite is not read.
pub fn leaves_out(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  reading reading: Reading,
) -> Result(List(Spell4Id), Unevaluated) {
  use <- bool.guard(when: reading == Ordinary, return: Ok([]))
  let prerequisite_id = case spell4.get(tables:, id: Spell4Id(spell4_id)) {
    Ok(row) -> row.prerequisite_id_aoe_target
    Error(Nil) -> 0
  }
  use <- bool.guard(when: prerequisite_id == 0, return: Ok([]))
  let refused = Error(AreaGateNotRead(spell4_id:, prerequisite_id:))
  case gate_where(tables:, prerequisite_id:, asks: fn(_) { True }) {
    Ok(#(row, gate)) -> {
      let types = game_prerequisite.condition_types(row:)
      let casts = game_prerequisite.live_cast_spells(row:)
      let under_none =
        types != []
        && list.all(types, fn(type_id) { type_id == target_of_live_cast_type })
        && { list.length(types) == 1 || !game_prerequisite.is_any(row:) }
        && game_prerequisite.check(
          prerequisite: gate,
          subject: game_prerequisite.bare_subject(),
        )
        == game_prerequisite.Passes
      let a_player =
        types != []
        && list.all(types, fn(type_id) { type_id == is_player_type })
        && game_prerequisite.check(
          prerequisite: gate,
          subject: game_prerequisite.Subject(
            ..game_prerequisite.bare_subject(),
            first_unit: game_prerequisite.TheChecker,
          ),
        )
        == game_prerequisite.Passes
      let unheld =
        types != []
        && list.all(types, fn(type_id) { type_id == effect_held_type })
        && verdict_of_no_cast(
          tables:,
          prerequisite_id:,
          casts: casts_of(reading),
        )
        == Some(game_prerequisite.Passes)
      case under_none, a_player || unheld {
        True, _ -> Ok(casts)
        False, True -> Ok([])
        False, False -> refused
      }
    }
    Error(Nil) -> refused
  }
}

const is_player_type = 39

const effect_held_type = 102

fn casts_of(reading reading: Reading) -> List(Int) {
  case reading {
    Kit(casts:) -> casts
    Ordinary -> []
  }
}

/// How long a unit a go of a boss's cast selects stays under the spell: the longest
/// durationTime of its Fluff rows, which the server sends to no one and applies no other way
/// (`Spell4Effects.effectType.17`); 0 for none, and for an ordinary creature.
pub fn holds_ms(
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  reading reading: Reading,
) -> Int {
  use <- bool.guard(when: reading == Ordinary, return: 0)
  spell_plan.effects_of(sources:, spell4_id:)
  |> list.filter(fn(effect) {
    effect_kind.kind_of(effect.effect_type) == effect_kind.Fluff
  })
  |> list.fold(0, fn(longest, effect) { int.max(longest, effect.duration_time) })
}

/// Why a special with no area row is not a cast at its own target. The client never reads
/// `Spell4Effects.targetFlags`; this project reads flag 2 on every row with the targeting kind 1
/// (`Spell4TargetMechanics.targetType`, the cast at its target) as "the cast's own target",
/// a marked guess.
pub type NotAimed {
  /// A damage, state or forced-move row, other than a move of the creature itself, whose
  /// targetFlags is not 2 alone: it aims at the caster or at foes around, which no area row
  /// chooses.
  RowNotAimedAtTarget(spell4_effects_id: Int, target_flags: Int)
  /// The spell's targeting kind is not 1 (`Spell4TargetMechanics.targetType`).
  TargetingKindNotTarget(target_type: Int)
  /// The tables lack the Spell4Base or Spell4TargetMechanics row the kind is read from.
  TargetingKindNotRead
  /// A Spell4Telegraph row draws something the load does not place for a cast with no area row.
  TelegraphDrawn(spell4_telegraph_id: Int)
}

/// The plan of a spell a creature casts, planned alone.
pub fn creature_spell(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
) -> Result(spell_plan.Spell, spell_plan.PlanError) {
  spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: [])
}

/// A channel the creature's round can carry, given the spell's go times (`times_ms`, which
/// `gos_rise` has found to hold a go). A field (ChanneledField) is carried whatever its
/// finish, which the creature's fight writes (`creature_combat.Field`); it lies where its area
/// row places it, so one with no area row is refused. A Channeled spell with a finish after its
/// last pulse (`spell_plan.finish_after_ms`) is refused.
fn channel_carried(
  spell4_id spell4_id: Int,
  spell spell: spell_plan.Spell,
  times_ms times_ms: List(Int),
  has_area has_area: Bool,
) -> Result(Nil, Unevaluated) {
  use <- bool.guard(
    when: spell.method == spell_plan.ChanneledField,
    return: case has_area {
      True -> Ok(Nil)
      False -> Error(FieldWithNoArea(spell4_id:))
    },
  )
  case spell_plan.finish_after_ms(spell:), list.last(times_ms) {
    Some(max_time_ms), Ok(last_pulse_ms) ->
      Error(ChannelEndsAfterItsLastPulse(
        spell4_id:,
        max_time_ms:,
        last_pulse_ms:,
      ))
    _, _ -> Ok(Nil)
  }
}

/// The go times of a special: at least one, each above the one before.
fn gos_rise(
  spell4_id spell4_id: Int,
  times_ms times_ms: List(Int),
) -> Result(Nil, Unevaluated) {
  case times_ms {
    [] -> Error(NoGo(spell4_id:))
    [_, ..after] ->
      case
        list.zip(times_ms, after)
        |> list.all(fn(pair) { pair.0 < pair.1 })
      {
        True -> Ok(Nil)
        False -> Error(GosDoNotRise(spell4_id:, times_ms:))
      }
  }
}

/// The indexes of the gos a row's phase flags name: bit n is go n, and a bit at or above
/// the go count names no go (`Spell4Effects.phaseFlags`).
fn gos_named(
  phase_flags phase_flags: Int,
  go_count go_count: Int,
) -> List(Int) {
  spell_plan.go_numbers(go_count:)
  |> list.filter(fn(go) { spell_effect.names_phase(phase_flags:, phase: go) })
}

/// The rows a strike is made of: the damage rows and state rows.
fn strike_gos_rows(
  effects effects: List(Spell4Effects),
) -> List(Spell4Effects) {
  list.filter(effects, fn(effect) {
    let kind = effect_kind.kind_of(effect.effect_type)
    kind == effect_kind.Damage || kind == effect_kind.CrowdControl
  })
}

/// The indexes of the gos the damage rows and state rows name, in go order: a go a state row
/// alone names still strikes, and a go a move of the creature itself alone names does not.
fn strike_gos_of(
  effects effects: List(Spell4Effects),
  go_count go_count: Int,
) -> List(Int) {
  strike_gos_rows(effects:)
  |> list.flat_map(fn(effect) {
    gos_named(phase_flags: effect.phase_flags, go_count:)
  })
  |> list.unique
  |> list.sort(int.compare)
}

/// The damage rows, state rows or moves of the creature name at least one go of the cast, or,
/// for a boss's cast, a child's Proxy row does: `NoStrikePhase` otherwise.
fn strike_gos_named(
  spell4_id spell4_id: Int,
  effects effects: List(Spell4Effects),
  go_count go_count: Int,
  reading reading: Reading,
) -> Result(Nil, Unevaluated) {
  let moves = fn(effect: Spell4Effects) {
    moves_itself(effect:)
    && gos_named(phase_flags: effect.phase_flags, go_count:) != []
  }
  let starts_a_child = fn(effect: Spell4Effects) {
    reading != Ordinary
    && is_proxy(effect:)
    && gos_named(phase_flags: effect.phase_flags, go_count:) != []
  }
  case
    strike_gos_of(effects:, go_count:),
    list.any(effects, moves) || list.any(effects, starts_a_child)
  {
    [], False -> Error(NoStrikePhase(spell4_id:))
    [], True | [_, ..], _ -> Ok(Nil)
  }
}

/// The spell's effect rows are of damage, state, forced move and NpcExecutionDelay alone: the
/// first other row is the refusal.
fn only_strike_and_delay(
  effects effects: List(Spell4Effects),
  reading reading: Reading,
) -> Result(Nil, Unevaluated) {
  list.try_each(effects, fn(effect) {
    let refused =
      Error(OtherEffectType(
        spell4_effects_id: effect.id,
        effect_type: effect.effect_type,
      ))
    case effect_kind.kind_of(effect.effect_type) {
      effect_kind.Damage
      | effect_kind.NpcExecutionDelay
      | effect_kind.CrowdControl
      | effect_kind.ForcedMove -> Ok(Nil)
      // A boss's cast starts its children (`proxies`); no other creature's does.
      effect_kind.Proxy ->
        case reading {
          Kit(..) -> Ok(Nil)
          Ordinary -> refused
        }
      effect_kind.Transference
      | effect_kind.VitalModifier
      | effect_kind.Fluff
      | effect_kind.ForceRemove
      | effect_kind.PropertyModifier
      | effect_kind.CooldownModifier
      | effect_kind.Stealth
      | effect_kind.RemoveStealth
      | effect_kind.Heal(..)
      | effect_kind.ShieldOverload
      | effect_kind.Proc
      | effect_kind.InterruptArmor
      | effect_kind.Scale
      | effect_kind.ItemVisualSwap
      | effect_kind.RavelSignal
      | effect_kind.PropertyConversion
      | effect_kind.FullScreenEffect
      | effect_kind.DisguiseOutfit
      | effect_kind.Absorption
      | effect_kind.Activate
      | effect_kind.Immunity
      | effect_kind.SummonPet
      | effect_kind.SummonMount
      | effect_kind.SummonVanityPet
      | effect_kind.GiveSchematic
      | effect_kind.Despawn
      | effect_kind.UnitState
      | effect_kind.QuestAdvance
      | effect_kind.ChargeChange
      | effect_kind.Teleport
      | effect_kind.RapidTransport
      | effect_kind.UnlockActionBar
      | effect_kind.FacilityModification
      | effect_kind.UnlockMount
      | effect_kind.UnlockVanityPet
      | effect_kind.Disembark
      | effect_kind.AddSpell
      | effect_kind.SummonCreature
      | effect_kind.RewardPropertyModifier
      | effect_kind.Unread(..) -> refused
    }
  })
}

/// The ids of the spell's effect rows the reading leaves out of a cast, in the order they take
/// effect. `sources` are the plan's rows (`spell_plan.sources_of`).
pub fn left_out(
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  reading reading: Reading,
) -> List(Int) {
  spell_plan.effects_of(sources:, spell4_id:)
  |> list.filter(fn(effect) { omitted(effect:, reading:) })
  |> list.map(fn(effect) { effect.id })
}

/// The effect rows of a spell a creature casts by the reading in a Normal world. An ordinary
/// creature's are all of them but the damage and state rows of another world
/// (`in_this_world`). A boss's cast goes without the rows the server has no meaning for
/// (`omitted`), without its Fluff rows (`holds_ms` keeps their time) and without every row,
/// of any type, that a gate fails: the world difficulty, or a condition on what no cast of the
/// boss puts on anyone (`verdict_of_no_cast`).
pub fn cast_rows(
  tables tables: table_store.Tables,
  effects effects: List(Spell4Effects),
  reading reading: Reading,
) -> List(Spell4Effects) {
  list.filter(effects, fn(effect) { !omitted(effect:, reading:) })
  |> list.filter_map(fn(effect) {
    let kind = effect_kind.kind_of(effect.effect_type)
    case reading {
      Ordinary ->
        case kind == effect_kind.Damage || kind == effect_kind.CrowdControl {
          True -> in_this_world(tables:, effect:)
          False -> Ok(effect)
        }
      Kit(casts:) ->
        case kind == effect_kind.Fluff {
          True -> Error(Nil)
          False -> in_boss_fight(tables:, effect:, casts:)
        }
    }
  })
}

/// Whether a boss's cast goes without the row: a row the server has no meaning for, a state
/// the client would hold until the server ended it, or a forced move on a struck player, which
/// the server builds for no creature's strike.
fn omitted(effect effect: Spell4Effects, reading reading: Reading) -> Bool {
  let kind = effect_kind.kind_of(effect.effect_type)
  reading != Ordinary
  && {
    kind == effect_kind.RavelSignal
    || kind == effect_kind.ForceRemove
    || kind == effect_kind.FacilityModification
    || { kind == effect_kind.CrowdControl && effect.duration_time == 0 }
    || { kind == effect_kind.ForcedMove && !moves_itself(effect:) }
  }
}

/// The row as a boss of these casts reads it in a Normal world: `Error(Nil)` when a gate of
/// its caster or target apply column fails, else the row with each column that passes read as
/// naming none. A column neither decides stays: a facing gate is judged at each go.
fn in_boss_fight(
  tables tables: table_store.Tables,
  effect effect: Spell4Effects,
  casts casts: List(Int),
) -> Result(Spell4Effects, Nil) {
  let gate = fn(prerequisite_id) {
    case verdict_of_no_cast(tables:, prerequisite_id:, casts:) {
      Some(game_prerequisite.Passes) -> Ok(0)
      Some(game_prerequisite.Fails) -> Error(Nil)
      Some(game_prerequisite.NotRead(..)) | None ->
        world_gated(tables:, prerequisite_id:)
    }
  }
  use caster <- result.try(gate(effect.prerequisite_id_caster_apply))
  use target <- result.map(gate(effect.prerequisite_id_target_apply))
  spell4_effects.Spell4Effects(
    ..effect,
    prerequisite_id_caster_apply: caster,
    prerequisite_id_target_apply: target,
  )
}

/// The verdict of a gate that asks for casts (type 15) or effects (type 102) of spells none of
/// which the boss casts, so that no unit is ever under one or holds one; `None` for any other
/// gate, and for one on an effect whose row the client's table lacks, which fails the load
/// (`held_effects_read`).
fn verdict_of_no_cast(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
  casts casts: List(Int),
) -> Option(game_prerequisite.Verdict) {
  gate_where(tables:, prerequisite_id:, asks: fn(row) {
    let under =
      list.map(game_prerequisite.live_cast_spells(row:), fn(cast) { cast.value })
    let held = game_prerequisite.held_effect_ids(row:)
    let putting =
      list.try_map(held, fn(effect_id) {
        spell4_effects.get(tables, Spell4EffectsId(effect_id))
        |> result.map(fn(effect) { effect.spell_id })
      })
    case putting {
      Ok(putting) ->
        { under != [] || held != [] }
        && !list.any(list.append(under, putting), list.contains(casts, _))
      Error(Nil) -> False
    }
  })
  |> result.map(fn(found) {
    game_prerequisite.check(
      prerequisite: found.1,
      subject: game_prerequisite.Subject(
        ..game_prerequisite.bare_subject(),
        effects_held: Some([]),
      ),
    )
  })
  |> option.from_result
}

/// The row as a creature of a Normal world reads it: `Error(Nil)` when the world difficulty the
/// server tells fails its caster or target apply column, else the row with each column the world
/// passes read as naming none. A column the world does not decide stays.
fn in_this_world(
  tables tables: table_store.Tables,
  effect effect: Spell4Effects,
) -> Result(Spell4Effects, Nil) {
  use caster <- result.try(world_gated(
    tables:,
    prerequisite_id: effect.prerequisite_id_caster_apply,
  ))
  use target <- result.map(world_gated(
    tables:,
    prerequisite_id: effect.prerequisite_id_target_apply,
  ))
  spell4_effects.Spell4Effects(
    ..effect,
    prerequisite_id_caster_apply: caster,
    prerequisite_id_target_apply: target,
  )
}

/// The apply column as a Normal world reads it (`prerequisite.of_world`): 0, naming none, when
/// the world passes the prerequisite, `Error(Nil)` when it fails it, and the id as it is when
/// another condition decides or the prerequisite keeps none.
fn world_gated(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
) -> Result(Int, Nil) {
  let verdict =
    gate_where(tables:, prerequisite_id:, asks: fn(row) {
      game_prerequisite.condition_types(row:) != []
    })
    |> result.map(fn(found) {
      game_prerequisite.check(
        prerequisite: found.1,
        subject: game_prerequisite.of_world(),
      )
    })
  case verdict {
    Ok(game_prerequisite.Passes) -> Ok(0)
    Ok(game_prerequisite.Fails) -> Error(Nil)
    Ok(game_prerequisite.NotRead(..)) | Error(Nil) -> Ok(prerequisite_id)
  }
}

/// The damage effects of the spell, without those a Veteran world's gate keeps.
fn damage_effects_here(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> List(Spell4Effects) {
  damage_effects(tables:, spell4_id:)
  |> list.filter_map(in_this_world(tables:, effect: _))
}

/// The crowd-control state rows (type 4) and forced-move rows (type 3) of the spell's effects
/// (`strike_effects`, the plan's grouped rows built once by the load) that name the go `go`, as
/// the strike of that go carries them. A forced move on a player is the server's own throw
/// (`Spell4Effects.effectType.3.player`), which a strike does not build: a move row aimed at a
/// foe, with no delay and no prerequisite, adds no state, and neither does a move of the
/// creature itself (`move_named` reads it). A move aimed at the caster and others, or one at a
/// foe behind a prerequisite or a delay, is refused. A state row aimed by a targetFlags the
/// plan reads (1 to 7) and not at the caster, with no delay, no prerequisite and a duration, of
/// a state the client's rules are read for, is carried (`Spell4Effects.effectType.4`). The first
/// row the load does not carry is the refusal (`StateRowRefused`). The rows that are not cast
/// (`cast_rows`) are passed over.
pub fn states_named(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  go go: Int,
  reading reading: Reading,
) -> Result(List(creature_combat.GoState), Unevaluated) {
  cast_rows(tables:, effects: strike_effects(tables:, spell4_id:), reading:)
  |> list.filter(fn(effect) {
    effect_kind.kind_of(effect.effect_type) != effect_kind.Damage
    && spell_effect.names_phase(phase_flags: effect.phase_flags, phase: go)
  })
  |> list.try_fold([], fn(states, effect) {
    use state <- result.map(state_carried(effect:, reading:))
    case state {
      Some(state) -> [state, ..states]
      None -> states
    }
  })
  |> result.map(list.reverse)
}

/// The turn a boss makes on itself from go `go`: the move of itself that names the go when it
/// has no distance (dataBits02), a number of turns (dataBits08, a 32-bit float) and a spell
/// that targets the caster (targeting kind 0): over its flight time (dataBits03) the client turns
/// the unit that many times round (`Spell4Effects.88833`, `movement_command.kind_20`) and it
/// goes nowhere. `None` for any other row and for an ordinary creature.
pub fn turn_named(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  go go: Int,
  reading reading: Reading,
) -> Option(creature_combat.Turn) {
  let turning = {
    use <- bool.guard(when: reading == Ordinary, return: Error(Nil))
    use effect <- result.try(
      list.find(strike_effects(tables:, spell4_id:), fn(effect) {
        moves_itself(effect:)
        && spell_effect.names_phase(phase_flags: effect.phase_flags, phase: go)
      }),
    )
    use spell <- result.try(spell4.get(tables:, id: Spell4Id(spell4_id)))
    use kind <- result.try(targeting_kind(tables:, spell:))
    use move <- result.try(
      forced_move.of_row(row: effect) |> result.replace_error(Nil),
    )
    use turns <- result.try(float32.of_column(number: effect.data_bits08))
    case kind, move.max_distance, turns == 0.0 {
      0, 0.0, False ->
        Ok(creature_combat.Turn(turns:, duration_ms: move.flight_ms))
      _, _, _ -> Error(Nil)
    }
  }
  option.from_result(turning)
}

/// Whether the row moves the creature that casts it: a forced move aimed at the caster alone
/// (targetFlags 1).
fn moves_itself(effect effect: Spell4Effects) -> Bool {
  effect_kind.kind_of(effect.effect_type) == effect_kind.ForcedMove
  && spell_plan.aim_of(target_flags: effect.target_flags)
  == Ok(spell_plan.AimsAtCaster)
}

/// The move of the creature itself that go `go` carries: the spell's type 3 row aimed at the
/// caster alone that names the go (`moves_itself`), `None` when none does. The load refuses a
/// second such row in the go (`SecondMoveInGo`), and what `move_carried` refuses.
pub fn move_named(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  go go: Int,
) -> Result(Option(forced_move.Move), Unevaluated) {
  let named =
    strike_effects(tables:, spell4_id:)
    |> list.filter(fn(effect) {
      moves_itself(effect:)
      && spell_effect.names_phase(phase_flags: effect.phase_flags, phase: go)
    })
  case named {
    [] -> Ok(None)
    [effect] -> move_carried(effect:)
    [_, second, ..] ->
      Error(StateRowRefused(
        spell4_effects_id: second.id,
        why: SecondMoveInGo(go:),
      ))
  }
}

/// The move a row that moves the creature itself asks for, or the reason the load does not
/// carry it. A move measured from the caster (dataBits05 flag 1) is measured from the unit
/// it moves, so one of no distance (`still_within_m`) moves nothing, `None`, and a longer one
/// is refused: its direction would be dataBits07's (`Spell4Effects.effectType.3`).
fn move_carried(
  effect effect: Spell4Effects,
) -> Result(Option(forced_move.Move), Unevaluated) {
  let refused = fn(why) {
    Error(StateRowRefused(spell4_effects_id: effect.id, why:))
  }
  use <- behind_nothing(effect:, refused:)
  case forced_move.of_row(row: effect) {
    Error(error) -> refused(MoveRowNotRead(error:))
    Ok(move) ->
      case
        spell_effect.has_flag(flags: move.flags, bit: 1),
        move.max_distance >. float32.rounded(still_within_m)
      {
        False, _ -> Ok(Some(move))
        True, False -> Ok(None)
        True, True -> refused(MoveReferredToCaster)
      }
  }
}

/// The state a state or move row puts on a struck player, `None` for a move row the strike does
/// not build and for a move of the creature itself (`move_named`), or the reason the load does
/// not carry the row.
fn state_carried(
  effect effect: Spell4Effects,
  reading reading: Reading,
) -> Result(Option(creature_combat.GoState), Unevaluated) {
  let refused = fn(why) {
    Error(StateRowRefused(spell4_effects_id: effect.id, why:))
  }
  let is_move =
    effect_kind.kind_of(effect.effect_type) == effect_kind.ForcedMove
  use <- bool.guard(when: moves_itself(effect:), return: Ok(None))
  use aim <- result.try(
    spell_plan.aim_of(target_flags: effect.target_flags)
    |> result.replace_error(StateRowRefused(
      spell4_effects_id: effect.id,
      why: StateAimNotRead(target_flags: effect.target_flags),
    )),
  )
  use <- bool.guard(
    when: spell_plan.reaches_caster(aim:),
    return: refused(case is_move {
      True -> MoveAimedAtCasterAndOthers
      False -> StateAimedElsewhere
    }),
  )
  use <- bool.guard(
    when: !is_move && spell_effect.has_flag(flags: effect.flags, bit: 2),
    return: refused(StateUntilRemoved),
  )
  // A boss's delayed state is a later go of its cast, so its row keeps its delay until the
  // load makes that go (genesis_prime/shared/creature/spawn).
  let #(effect, delay_ms) = case reading, is_move {
    Kit(..), False -> #(
      spell4_effects.Spell4Effects(..effect, delay_time: 0),
      effect.delay_time,
    )
    Kit(..), True | Ordinary, _ -> #(effect, 0)
  }
  use <- behind_nothing(effect:, refused:)
  use <- bool.guard(when: is_move, return: Ok(None))
  use <- bool.guard(
    when: effect.duration_time == 0,
    return: refused(StateWithoutDuration),
  )
  case effect.data_bits00 {
    state if state < 0 || state > 27 || state == 19 || state == 20 ->
      refused(StateNotRead(state:))
    state ->
      Ok(
        Some(creature_combat.GoState(
          effect_id: effect.id,
          keeps_full_length: spell_effect.has_flag(
            flags: effect.data_bits02,
            bit: 2,
          ),
          row: crowd_control.Row(
            state: crowd_control_state.from_value(state),
            delay_ms:,
            lasts: lasts.of_row(
              until_removed: False,
              duration_ms: effect.duration_time,
            ),
            armor_removed: effect.data_bits03,
          ),
        )),
      )
  }
}

/// Runs the rest when the row names no prerequisite and has no delay, else refuses it by
/// `refused`, as `StateBehindPrerequisite` or `StateDelayed`.
fn behind_nothing(
  effect effect: Spell4Effects,
  refused refused: fn(StateRefusal) -> Result(a, Unevaluated),
  rest rest: fn() -> Result(a, Unevaluated),
) -> Result(a, Unevaluated) {
  case prerequisite_of(effect:) {
    Some(prerequisite_id) -> refused(StateBehindPrerequisite(prerequisite_id:))
    None if effect.delay_time > 0 ->
      refused(StateDelayed(delay_ms: effect.delay_time))
    None -> rest()
  }
}

/// The first prerequisite the row names among its five columns.
fn prerequisite_of(effect effect: Spell4Effects) -> Option(Int) {
  list.find(
    [
      effect.prerequisite_id_caster_apply,
      effect.prerequisite_id_target_apply,
      effect.prerequisite_id_caster_persistence,
      effect.prerequisite_id_target_persistence,
      effect.prerequisite_id_target_suspend,
    ],
    fn(prerequisite_id) { prerequisite_id != 0 },
  )
  |> option.from_result
}

/// The spell has an area row its telegraph can be read from by the creature reading
/// (`spell_area.CreatureReading`: the shapes it builds), its
/// rows are placed alike, on the caster or on the cast's target (`spell_area.PlacedApart`), the
/// hit shapes of each of its gos read (`spell_area.hit_shapes_by_go`), and at least one of its
/// strike gos (`strike_gos_of`) has a hit shape: a cast none of whose strike gos can strike is
/// `NoGoCanStrike`, whatever creature casts it.
fn area_read(
  tables tables: table_store.Tables,
  spell spell: Spell4,
  times_ms times_ms: List(Int),
  effects effects: List(Spell4Effects),
) -> Result(Nil, Unevaluated) {
  let spell4_id = spell.id
  case spell_area.area_of_spell(tables:, spell4_id: Spell4Id(spell4_id)) {
    Error(error) -> Error(AreaNotRead(spell4_id:, error:))
    Ok(None) -> aimed_alone(tables:, spell:, effects:)
    Ok(Some(_)) -> {
      use shapes <- result.try(
        spell_area.hit_shapes_by_go(
          tables:,
          spell4_id: Spell4Id(spell4_id),
          go_times_ms: times_ms,
        )
        |> result.map_error(fn(error) { AreaNotRead(spell4_id:, error:) }),
      )
      let strike_gos = strike_gos_of(effects:, go_count: list.length(times_ms))
      let can_strike =
        list.index_map(shapes, fn(shape, go) {
          option.is_some(shape) && list.contains(strike_gos, go)
        })
        |> list.any(fn(strikes) { strikes })
      let only_starts_children = strike_gos == [] && list.any(effects, is_proxy)
      case can_strike || only_starts_children {
        True -> Ok(Nil)
        False -> Error(NoGoCanStrike(spell4_id:))
      }
    }
  }
}

/// A spell with no area row strikes its own target alone: its targeting kind is 1
/// (`Spell4TargetMechanics.targetType`), every damage, state and forced-move row, bar a move of
/// the creature itself, has targetFlags 2 and no Spell4Telegraph row of it draws anything (a
/// hit twin included). The rows' hit shapes are then the row's (`spell_area.hit_shapes_by_go`
/// gives `InsideRow` for a spell with no hit row), and `strike_gos_named` has found a go its
/// damage rows, state rows or moves name.
pub fn aimed_alone(
  tables tables: table_store.Tables,
  spell spell: Spell4,
  effects effects: List(Spell4Effects),
) -> Result(Nil, Unevaluated) {
  let spell4_id = spell.id
  aimed_alone_why(tables:, spell:, effects:)
  |> result.map_error(fn(not_aimed) { NoAreaRow(spell4_id:, not_aimed:) })
}

fn aimed_alone_why(
  tables tables: table_store.Tables,
  spell spell: Spell4,
  effects effects: List(Spell4Effects),
) -> Result(Nil, NotAimed) {
  let spell4_id = spell.id
  // A boss's cast whose own rows strike nobody and that starts children aims at no one, and
  // may draw: it has no strike for a shape to differ from (Vicious Barrage, Spell4 38465).
  let starts_children_alone =
    list.any(effects, is_proxy) && strike_gos_rows(effects:) == []
  use <- bool.guard(when: starts_children_alone, return: Ok(Nil))
  use Nil <- result.try(
    list.try_each(effects, fn(effect) {
      let aimed_at_target =
        spell_plan.aim_of(target_flags: effect.target_flags)
        == Ok(spell_plan.AimsAtPrimaryTarget)
      case
        aimed_at_target
        || moves_itself(effect:)
        || effect_kind.kind_of(effect.effect_type)
        == effect_kind.NpcExecutionDelay
        || is_proxy(effect:)
      {
        True -> Ok(Nil)
        False ->
          Error(RowNotAimedAtTarget(
            spell4_effects_id: effect.id,
            target_flags: effect.target_flags,
          ))
      }
    }),
  )
  use Nil <- result.try(
    case
      target_mechanic.rows_of_base(
        tables:,
        base_id: spell4.spell4_base_id_base_spell(spell),
      )
    {
      Error(_) -> Error(TargetingKindNotRead)
      Ok(#(_, mechanics)) if mechanics.target_type == 1 -> Ok(Nil)
      Ok(#(_, mechanics)) ->
        Error(TargetingKindNotTarget(target_type: mechanics.target_type))
    },
  )
  case telegraph_entries.links_of(tables:, spell4_id:) {
    [link, ..] -> Error(TelegraphDrawn(spell4_telegraph_id: link.id))
    [] -> Ok(Nil)
  }
}

/// Each NpcExecutionDelay row of the spell is one the plan applies, names the cast's last go and
/// no other, and sits behind no prerequisite. A boss's row that does not name the last go is
/// left out.
fn delays_checked(
  sources sources: spell_plan.Sources,
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  effects effects: List(Spell4Effects),
  go_count go_count: Int,
  reading reading: Reading,
) -> Result(Nil, Unevaluated) {
  let place =
    spell_plan.RowPlace(
      struck_by: None,
      spends_all: False,
      hits_foes: True,
      throws_target: False,
      finds_allies: False,
      ends_as_aura: False,
    )
  list.filter(effects, fn(effect) {
    effect_kind.kind_of(effect.effect_type) == effect_kind.NpcExecutionDelay
    && {
      reading == Ordinary
      || list.contains(
        gos_named(phase_flags: effect.phase_flags, go_count:),
        go_count - 1,
      )
    }
  })
  |> list.try_each(fn(effect) {
    use reading <- result.try(
      spell_plan.read_row(tables:, sources:, place:, effect:)
      |> result.map_error(fn(error) { NotPlanned(spell4_id:, error:) }),
    )
    use delay <- result.try(case reading {
      spell_plan.Applied(spell_plan.ReadEffects(effects: planned)) ->
        list.find_map(planned, fn(one) { spell_plan.as_delay(one.kind) })
        |> result.replace_error(DelayNotApplied(spell4_effects_id: effect.id))
      spell_plan.Applied(spell_plan.ReadProc(..))
      | spell_plan.Applied(spell_plan.ReadProxy(..))
      | spell_plan.Held(..)
      | spell_plan.LeftOut(..)
      | spell_plan.ReadByArea
      | spell_plan.ReadByActivation ->
        Error(DelayNotApplied(spell4_effects_id: effect.id))
    })
    use Nil <- result.try(
      case gos_named(phase_flags: delay.phase_flags, go_count:) {
        [go] if go == go_count - 1 -> Ok(Nil)
        gos ->
          Error(DelayNamesAnotherGo(
            spell4_effects_id: effect.id,
            gos:,
            last_go: go_count - 1,
          ))
      },
    )
    case prerequisite_of(effect:) {
      Some(prerequisite_id) ->
        Error(DelayBehindPrerequisite(
          spell4_effects_id: effect.id,
          prerequisite_id:,
        ))
      None -> Ok(Nil)
    }
  })
}

/// The damage effects of the spell that apply to a creature of `difficulty`.
fn applying(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  difficulty difficulty: Int,
) -> Result(List(Spell4Effects), Unevaluated) {
  damage_effects_here(tables:, spell4_id:)
  |> list.try_fold([], fn(applying, effect) {
    use Nil <- result.try(strikes_once(effect:))
    use found <- result.try(condition(tables:, effect:))
    case found {
      Unconditional -> Ok([effect, ..applying])
      Gated(prerequisite:) ->
        case
          game_prerequisite.check(
            prerequisite:,
            subject: game_prerequisite.of_difficulty(difficulty:),
          )
        {
          game_prerequisite.Passes -> Ok([effect, ..applying])
          game_prerequisite.Fails -> Ok(applying)
          game_prerequisite.NotRead(prerequisite_type:) ->
            Error(OtherType(
              spell4_effects_id: effect.id,
              prerequisite_id: game_prerequisite.id(prerequisite:).value,
              type_id: prerequisite_type,
            ))
        }
    }
  })
  |> result.map(list.reverse)
}

/// The damage effects of the spell that apply to a creature of `difficulty`, each with the
/// formula its damage comes from: `applying`, then each effect's formula
/// (`damage.formula_of`) with a multiplier that is finite and parameters the creature
/// formula reads (`damage.creature_unread`). The one rule the kind load, the spawn load and
/// the import of the retail record all take a creature's spell by.
pub fn formulas(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  difficulty difficulty: Int,
) -> Result(List(#(Spell4Effects, damage.Formula)), Unevaluated) {
  use effects <- result.try(applying(tables:, spell4_id:, difficulty:))
  list.try_map(effects, fn(effect) {
    use formula <- result.try(
      damage.formula_of(effect:)
      |> result.replace_error(MultiplierNotFinite(
        spell4_effects_id: effect.id,
        bits: effect.data_bits00,
      )),
    )
    case damage.creature_unread(formula:) {
      Some(damage.Unread(parameter_kind:)) ->
        Error(FormulaNotRead(spell4_effects_id: effect.id, parameter_kind:))
      None -> Ok(#(effect, formula))
    }
  })
}

/// Whether a creature of `difficulty` can strike with the spell: the damage effects it
/// applies are ones the server evaluates (`applying`) and their formulas read for a
/// creature (`formulas`). `Error` names the first that is not, as the spawn load would
/// refuse it, so the kind load can refuse a row before any spawn starts.
pub fn loadable(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  difficulty difficulty: Int,
) -> Result(Nil, Unevaluated) {
  formulas(tables:, spell4_id:, difficulty:) |> result.replace(Nil)
}

/// Whether the spell gives every caster nothing to a creature of `difficulty`: it has damage
/// effects that apply and every one's formula is worth 0 whatever the caster's stats
/// (`damage.gives_nothing`). A spell with no applying damage effect, or one `formulas` cannot
/// read, is not worth nothing: `loadable` judges those.
pub fn worth_nothing(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  difficulty difficulty: Int,
) -> Bool {
  case formulas(tables:, spell4_id:, difficulty:) |> result.unwrap(or: []) {
    [_, ..] as found ->
      list.all(found, fn(effect) { damage.gives_nothing(formula: effect.1) })
    [] -> False
  }
}

/// A damage effect with no tickTime, which strikes once; a tickTime is a periodic
/// effect, which one blow per effect would strike once instead of every tick.
fn strikes_once(effect effect: Spell4Effects) -> Result(Nil, Unevaluated) {
  case effect.tick_time {
    0 -> Ok(Nil)
    tick_ms -> Error(PeriodicDamage(spell4_effects_id: effect.id, tick_ms:))
  }
}

/// An effect's caster prerequisite as the server evaluates it.
type Condition {
  Unconditional
  /// A row whose one kept condition is of type 179.
  Gated(prerequisite: game_prerequisite.Prerequisite)
}

fn condition(
  tables tables: table_store.Tables,
  effect effect: Spell4Effects,
) -> Result(Condition, Unevaluated) {
  case effect.prerequisite_id_caster_apply {
    0 -> Ok(Unconditional)
    id -> {
      use row <- result.try(
        prerequisite.get(tables, PrerequisiteId(id))
        |> result.replace_error(NoPrerequisiteRow(
          spell4_effects_id: effect.id,
          prerequisite_id: id,
        )),
      )
      case game_prerequisite.condition_types(row:) {
        [type_id] if type_id == difficulty_type -> loaded(tables:, effect:, id:)
        [type_id, ..] ->
          Error(OtherType(
            spell4_effects_id: effect.id,
            prerequisite_id: id,
            type_id:,
          ))
        [] ->
          Error(OtherType(
            spell4_effects_id: effect.id,
            prerequisite_id: id,
            type_id: 0,
          ))
      }
    }
  }
}

/// The prerequisite with its nested rows loaded from the client's tables.
fn loaded(
  tables tables: table_store.Tables,
  effect effect: Spell4Effects,
  id id: Int,
) -> Result(Condition, Unevaluated) {
  game_prerequisite.load(
    id: PrerequisiteId(id),
    lookups: game_prerequisite.lookups_of(tables:),
  )
  |> result.map(fn(loaded) { Gated(prerequisite: loaded) })
  |> result.map_error(fn(error) {
    case error {
      game_prerequisite.NoPrerequisiteRow(..) ->
        NoPrerequisiteRow(spell4_effects_id: effect.id, prerequisite_id: id)
      game_prerequisite.PrerequisiteCycle(path:) ->
        NestedCycle(
          spell4_effects_id: effect.id,
          path: list.map(path, fn(on_the_way) { on_the_way.value }),
        )
      game_prerequisite.NoPositionalRequirementRow(id: arc_id) ->
        NoPositionalRequirementRow(
          spell4_effects_id: effect.id,
          positional_requirement_id: arc_id,
        )
      game_prerequisite.NoQuestObjectiveRow(objective_id:) ->
        NoQuestObjectiveRow(spell4_effects_id: effect.id, objective_id:)
      game_prerequisite.NoTradeskillTierRow(id: tier_id) ->
        NoTradeskillTierRow(
          spell4_effects_id: effect.id,
          tradeskill_tier_id: tier_id,
        )
      game_prerequisite.NoDyeColorRampRow(..)
      | game_prerequisite.NoDyeUnlockEntry(..) ->
        NoDyeRow(
          spell4_effects_id: effect.id,
          reason: game_prerequisite.describe_load_error(error:),
        )
    }
  })
}

/// A sentence for the load's refusal.
pub fn describe(unevaluated unevaluated: Unevaluated) -> String {
  case unevaluated {
    NoPrerequisiteRow(spell4_effects_id:, prerequisite_id:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " names caster prerequisite "
      <> int.to_string(prerequisite_id)
      <> ", which the client's Prerequisite table does not hold"
    OtherType(spell4_effects_id:, prerequisite_id:, type_id:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has caster prerequisite "
      <> int.to_string(prerequisite_id)
      <> " of type "
      <> int.to_string(type_id)
      <> ", which the server does not evaluate (only one condition of type 179, the difficulty)"
    NestedCycle(spell4_effects_id:, path:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has a caster prerequisite whose rows nest each other round a cycle: "
      <> string.join(list.map(path, int.to_string), " to ")
    NoPositionalRequirementRow(spell4_effects_id:, positional_requirement_id:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has a caster prerequisite with a type 108 condition naming PositionalRequirement "
      <> int.to_string(positional_requirement_id)
      <> ", which the client's table does not hold"
    NoQuestObjectiveRow(spell4_effects_id:, objective_id:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has a caster prerequisite with a quest condition whose quest names QuestObjective "
      <> int.to_string(objective_id)
      <> ", which the client's table does not hold"
    NoTradeskillTierRow(spell4_effects_id:, tradeskill_tier_id:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has a caster prerequisite with a type 19 condition naming TradeskillTier "
      <> int.to_string(tradeskill_tier_id)
      <> ", which the client's table does not hold"
    NoDyeRow(spell4_effects_id:, reason:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has a caster prerequisite with a type 245 condition: "
      <> reason
    PeriodicDamage(spell4_effects_id:, tick_ms:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has tickTime "
      <> int.to_string(tick_ms)
      <> ", a periodic damage effect, which a creature's attack does not strike every tick"
    SpendsByEmmId(spell4_id:, emm_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has innate cost EMM id "
      <> int.to_string(emm_id)
      <> ", which chooses its effects by points a creature's attack does not spend"
    CastPrerequisiteNotAnswered(spell4_id:, prerequisite_id:, type_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has cast prerequisite "
      <> int.to_string(prerequisite_id)
      <> " of type "
      <> int.to_string(type_id)
      <> ", which a creature's attack does not answer (only one condition of type 15, the target of a live cast, or none; type 0 is a row the client's table lacks or empty)"
    FormulaNotRead(spell4_effects_id:, parameter_kind:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " reads parameter type "
      <> int.to_string(parameter_kind)
      <> ", which the creature formula does not read"
    MultiplierNotFinite(spell4_effects_id:, bits:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has a multiplier, dataBits00 "
      <> int.to_string(bits)
      <> ", that is not a finite 32-bit float"
    NoSpellRow(spell4_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has no row in the client's Spell4 table"
    ChannelEndsAfterItsLastPulse(spell4_id:, max_time_ms:, last_pulse_ms:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " is a channel whose last pulse is at "
      <> int.to_string(last_pulse_ms)
      <> " ms and whose cast ends at channelMaxTime "
      <> int.to_string(max_time_ms)
      <> " ms, which the creature's round has no finish for"
    FieldWithNoArea(spell4_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " is a field (ChanneledField) with no area row (spell4AoeTargetConstraintsId 0), so it has no ground to lie on"
    FieldStartsAtTarget(spell4_id:, child_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " is a field (ChanneledField) that starts Spell4 "
      <> int.to_string(child_id)
      <> " at its target (targetFlags 2), which is the field's own unit"
    TargetStatesNotRead(spell4_id:, conditions_id:, mask:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has target conditions row "
      <> int.to_string(conditions_id)
      <> " (spell4CCConditionsIdTarget) whose ccStateMask "
      <> int.to_string(mask)
      <> " refuses the cast for a target that holds any of its states, which no creature special reads"
    NoTargetConditionsRow(spell4_id:, conditions_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has target conditions row "
      <> int.to_string(conditions_id)
      <> " (spell4CCConditionsIdTarget), which the client's Spell4CCConditions table does not hold"
    NotPlanned(spell4_id:, error:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " cannot be planned: "
      <> spell_plan.describe(error:)
    NoGo(spell4_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has no go time: its cast is held until its release"
    GosDoNotRise(spell4_id:, times_ms:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has go times in milliseconds that do not rise: "
      <> string.join(list.map(times_ms, int.to_string), ", ")
    NoStrikePhase(spell4_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has no damage or state row whose phaseFlags name a go, nor a move of the creature, so its cast does nothing"
    NoGoCanStrike(spell4_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has no go its damage rows name at which a hit row is drawn, so its cast strikes nobody"
    OtherEffectType(spell4_effects_id:, effect_type:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " has effect type "
      <> int.to_string(effect_type)
      <> ", which a creature's special does not apply (only damage, type 8, state, type 4, forced move, type 3, and NpcExecutionDelay, type 35)"
    NoAreaRow(spell4_id:, not_aimed:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has no area row (spell4AoeTargetConstraintsId 0), so its telegraph selects nobody, and it is not aimed at its cast's own target alone: "
      <> case not_aimed {
        RowNotAimedAtTarget(spell4_effects_id:, target_flags:) ->
          "Spell4Effects "
          <> int.to_string(spell4_effects_id)
          <> " has targetFlags "
          <> int.to_string(target_flags)
          <> ", not 2"
        TargetingKindNotTarget(target_type:) ->
          "its Spell4TargetMechanics targetType is "
          <> int.to_string(target_type)
          <> ", not 1 (the cast at its target)"
        TargetingKindNotRead ->
          "its Spell4Base or Spell4TargetMechanics row is missing"
        TelegraphDrawn(spell4_telegraph_id:) ->
          "Spell4Telegraph "
          <> int.to_string(spell4_telegraph_id)
          <> " draws a telegraph the load does not place"
      }
    AreaNotRead(spell4_id:, error:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has an area the load cannot read: "
      <> spell_area.describe(error:)
    DelayNotApplied(spell4_effects_id:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " is an NpcExecutionDelay row the plan does not apply: it has to aim at the caster alone, with a durationTime and a phaseFlags that names a go"
    DelayNamesAnotherGo(spell4_effects_id:, gos:, last_go:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " is an NpcExecutionDelay row that names "
      <> gos_sentence(gos:)
      <> ", and the creature's hold follows the cast's last go, go "
      <> int.to_string(last_go)
      <> ", alone"
    StateRowRefused(spell4_effects_id:, why:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " is a state or move row a creature's strike does not carry onto a player: "
      <> state_refusal_sentence(why:)
    DelayBehindPrerequisite(spell4_effects_id:, prerequisite_id:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " is an NpcExecutionDelay row behind prerequisite "
      <> int.to_string(prerequisite_id)
      <> ", which no creature rule reads for a hold"
    ProxyNotCast(spell4_effects_id:, why:) ->
      "Spell4Effects "
      <> int.to_string(spell4_effects_id)
      <> " is a Proxy row that starts no child of a boss's cast: "
      <> proxy_refusal_sentence(why:)
    GoOfSeveralGates(spell4_id:, go:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has damage rows of different facing gates at go "
      <> int.to_string(go)
      <> ", which holds one for all its blows"
    AreaGateNotRead(spell4_id:, prerequisite_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has area prerequisite "
      <> int.to_string(prerequisite_id)
      <> ", which the server does not read"
    NoHeldEffectRow(spell4_id:, prerequisite_id:, effect_id:) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " has a gate, prerequisite "
      <> int.to_string(prerequisite_id)
      <> ", on holding effect "
      <> int.to_string(effect_id)
      <> ", which the client's Spell4Effects table does not hold"
  }
}

/// The reason a boss's Proxy row is refused, as a sentence.
fn proxy_refusal_sentence(why why: ProxyRefusal) -> String {
  case why {
    ProxyRepeats(tick_ms:) ->
      "its tickTime, "
      <> int.to_string(tick_ms)
      <> " ms, repeats the child, which is read at the cast's target alone, for a time"
    ProxyTargetsNotRead(target_flags:) ->
      "its targetFlags, "
      <> int.to_string(target_flags)
      <> ", is none of the caster, the cast's target and each struck unit"
    ChildStartsChild(spell4_effects_id:) ->
      "its child starts a child of its own, by row "
      <> int.to_string(spell4_effects_id)
    ChildNotTaken(spell4_id:, error:) ->
      "its child Spell4 "
      <> int.to_string(spell4_id)
      <> " is not taken: "
      <> describe(unevaluated: error)
    ProxyGateNotRead(prerequisite_id:) ->
      "its prerequisite "
      <> int.to_string(prerequisite_id)
      <> " is not a facing gate on the struck unit"
  }
}

/// The reason a state or move row is refused, as a sentence.
fn state_refusal_sentence(why why: StateRefusal) -> String {
  case why {
    StateAimNotRead(target_flags:) ->
      "its targetFlags, "
      <> int.to_string(target_flags)
      <> ", is not one the plan reads: "
      <> spell_plan.aim_values_read_text(target_flags:)
    StateAimedElsewhere ->
      "its targetFlags has bit 1, so it is aimed at another unit"
    StateUntilRemoved ->
      "its flags have bit 2, so it lasts until its cast's effects end"
    StateBehindPrerequisite(prerequisite_id:) ->
      "it is behind prerequisite " <> int.to_string(prerequisite_id)
    StateDelayed(delay_ms:) ->
      "its delayTime is "
      <> int.to_string(delay_ms)
      <> " ms, and the client never applies a state whose go effect has a delay"
    StateWithoutDuration ->
      "its durationTime is 0: the client holds such a state until the server ends it (Spell4Effects.effectType.4.zero_duration), and the server has not chosen when a creature's state of this kind ends"
    StateNotRead(state:) ->
      "its state, " <> int.to_string(state) <> ", has no client rule read"
    MoveAimedAtCasterAndOthers ->
      "it is a forced move aimed at the caster and at others"
    MoveRowNotRead(error:) -> forced_move.describe_error(error:)
    MoveReferredToCaster ->
      "it is a move measured from the caster with a distance above "
      <> float.to_string(still_within_m)
      <> " m, and dataBits07 is not read"
    SecondMoveInGo(go:) ->
      "it is a second move of the creature in go " <> int.to_string(go)
  }
}

/// "go 1" and "go 1 and go 2" and "go 1, go 2 and go 3" for the gos' indexes, "no go" for none.
fn gos_sentence(gos gos: List(Int)) -> String {
  let named = list.map(gos, fn(go) { "go " <> int.to_string(go) })
  case list.reverse(named) {
    [] -> "no go"
    [only] -> only
    [last, ..before] ->
      string.join(list.reverse(before), ", ") <> " and " <> last
  }
}
