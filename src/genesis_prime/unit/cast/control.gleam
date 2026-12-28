//// The lasting modifiers, restrictions and crowd control a cast starts, and the cooldowns it arms.
//// Each row of the phase whose gate against the caster passes is listed in the target info of
//// each unit its targetFlags aim at; a row with a life gives the cast's node there its life.
////
//// - A go's lasting effects (genesis_prime/shared/spell/lasting): Fluff (17), Scale (18), ItemVisualSwap
////   (76), RavelSignal (81) and SpellForceRemove (80) listed on each struck unit, removals written
////   0x811 (`opcode.0x7f4.target_info`, `opcode.0x811`).
//// - A cast giving a unit a node it holds none on pushes the caster's oldest casts of its stack
////   off at the cap, the server's choice (`Spell4StackGroup.stackCap`); pushed off a creature, its
////   crowd-control states there end, which the client ends only with a 0x880 (`cc_state.end`).
//// - A go's property modifiers (genesis_prime/shared/unit/unit_properties): type 11 and 145 rows with a
////   life, listed on the caster, started and ended on its own timers as `CasterChangeStarts` and
////   `CasterChangeEnds`.
//// - A go's modifiers on creatures (`StruckChange`): `TargetChangeStarts` on each creature the go
////   hit, kept in `on_units`, told ended once as `TargetChangeEnds` when the node ends; one
////   caster's per creature, they do not stack.
//// - A go's changes on another player (genesis_prime/unit/sight/held_changes): absorb, armor and
////   `StruckChange` rows and a Proc row that applies nothing, told as `OtherPlayerChangeStarts`,
////   ended once as `OtherPlayerChangeEnds` with the node or on a `PlayerChangeEnd` timer (Spell4
////   propertyFlags 0x100), then one `OtherPlayerCastWent`.
//// - A press at oneself puts a type 11 row aimed at the primary target on the caster
////   (`caster_rows`; Spell4Effects 130474 and 203798 to 203801).
//// - A go's throws of creatures (`StruckMove`, genesis_prime/shared/combat/forced_move): `ForcedMoveStarts`
////   in the go's step with no delay, else a `ForcedMoveStart` timer.
//// - A go's despawns (`Spell4Effects.effectType.97`): one `CreatureDespawns` per creature the go
////   hit, in the go's step with the row's delay; the creature owns the delay (`despawns_told`).
//// - A go's unit states: one `CreatureHoldsUnitStates` per creature the go hit, rows in row order;
////   the creature owns each state's end (`Spell4Effects.effectType.15`, `unit_states_told`).
//// - A go's disguises (genesis_prime/shared/item/look): a type 112 row is a modifier whose change is a
////   `Look`, turned into the player's 0x933 and its viewers' `LookChanged`.
//// - A go's Interrupt Armor (`Spell4Effects.effectType.52`): a property modifier of property 44
////   (`PropertyModifier.armor`); the client has no case for it (`opcode.0x938.interrupt_armor`).
//// - A go's absorbs (`Spell4Effects.effectType.29`): an `AbsorbChange` starts a pool on the caster
////   from its stats as they stood before the go (genesis_prime/shared/combat/damage).
//// - A go's forced moves of the caster (`Spell4Effects.effectType.3.player`): listed with their
////   delay; the caster's client moves its own unit and reports the move in its next 0x637.
//// - A go's cooldown effects (`Spell4Effects.effectType.73`, genesis_prime/shared/combat/cooldown): they
////   start after the spell's own cooldowns (`0x14053e5a0`), act once or are kept to their lifetime
////   (`0x14046b7f0`, `opcode.0x7f4.effect_time`), each giving the node its lifetime
////   (`opcode.0x7fe`); the global cooldown never changes (`0x14046b920`), and no 0x804 is sent.

import genesis_prime/data/gap
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{type Spell4EffectsId}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/gate as cast_gate
import genesis_prime/unit/cast/heal as cast_heal
import genesis_prime/unit/cast/state.{
  type Aimed, type Applied, type Caster, type CasterChange, type Due,
  type Effect, type HeldRestriction, type OnCreature, type OnUnit, type Reached,
  type Restricting, type State, type Struck, Applied, Broadcast,
  CasterChangeStarts, ChargeLevel, ChargeStep, CooldownModifierEnds,
  CooldownModifierStarts, CreatureControlsEnd, CreatureDespawns,
  CreatureHoldsUnitStates, Deflected, DrainDue, FieldLook, Finish,
  ForcedMoveStart, ForcedMoveStarts, Go, HeldChange, HeldOnCreature,
  HeldOnPlayer, HeldRestriction, Hit, Immune, Look, ModifierEnd, ModifierStart,
  NodesEnd, OnCreature, OtherPlayerChangeStarts, PlayerChangeEnd, ProcDue,
  QuestAdvanceDue, RepeatHeld, Restricting, RestrictionEnd, Send, StartChild,
  StartHeld, State, StateEnd, TargetChangeStarts, TargetModifierStart, Tick,
  WindowEnd,
} as cast_state
import genesis_prime/unit/sight/held_changes
import genesis_prime/unit/sight/player_address.{type PlayerAddress}
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The delay of a property modifier on a creature ran out: it starts on the creature
/// (`TargetChangeStarts`) and the cast keeps it in `on_units` until an end of its
/// node; a cast that has ended since starts nothing.
pub fn target_modifier_started(
  cast cast: State,
  on on: OnCreature,
  modifier modifier: unit_properties.Modifier,
) -> #(State, List(Effect)) {
  let cast_id = on.source.cast_id
  let held = case cast_state.holder_of(cast:, cast_id:) {
    Ok(holder) -> dict.has_key(holder.nodes, on.unit_id)
    Error(Nil) -> False
  }
  use <- bool.guard(when: !held, return: #(cast, []))
  // A later go of the cast strikes the same creature again: its start replaces the
  // earlier one, which the creature replaces by source too.
  #(held_on(cast:, cast_id:, on: HeldOnCreature(creature: on)), [
    TargetChangeStarts(
      unit_id: on.unit_id,
      life: on.life,
      source: on.source,
      modifier:,
    ),
  ])
}

/// The cast `cast_id` holds the change `on` names, in place of one it held for the same
/// unit and source.
fn held_on(cast cast: State, cast_id cast_id: Int, on on: OnUnit) -> State {
  let kept =
    dict.get(cast.on_units, cast_id)
    |> result.unwrap([])
    |> list.filter(fn(held) {
      cast_state.held_unit_id(on: held) != cast_state.held_unit_id(on:)
      || cast_state.held_source(on: held) != cast_state.held_source(on:)
    })
  State(
    ..cast,
    on_units: dict.insert(cast.on_units, cast_id, list.append(kept, [on])),
  )
}

/// The changes the cast `cast_id` holds on the units `unit_ids` end: each that started is
/// told ended once and forgotten (`unit_end_told`), each that still waits for its delay
/// has its timer cancelled and is told nothing, and the end timer of a change on a player
/// is cancelled. A change already ended is not told again.
pub fn units_ended(
  cast cast: State,
  cast_id cast_id: Int,
  unit_ids unit_ids: List(Int),
) -> #(State, List(Effect)) {
  ended_where(
    cast:,
    cast_id:,
    unit_ids: list.contains(unit_ids, _),
    ending: fn(_) { True },
  )
}

/// The changes the cast `cast_id` holds on the unit `unit_id` end, as `units_ended` has
/// them, except a change on a player whose spell outlives its caster's sight: the caster's
/// removal of the unit does not end it, so it waits for its end timer.
pub fn unit_unseen(
  cast cast: State,
  cast_id cast_id: Int,
  unit_id unit_id: Int,
) -> #(State, List(Effect)) {
  ended_where(
    cast:,
    cast_id:,
    unit_ids: fn(id) { id == unit_id },
    ending: fn(on) {
      case on {
        HeldOnCreature(..) -> True
        HeldOnPlayer(sight: player_change.EndsWhenUnseen, ..) -> True
        HeldOnPlayer(sight: player_change.KeptWhenUnseen, ..) -> False
      }
    },
  )
}

/// The casts of `holds` that `removals` take off a creature while their node holds the
/// crowd-control states a strike landed there, each as the tell that ends the cast's
/// states on that creature. The node's creature is the life its round struck
/// (`lasting.Node.struck`); a node that holds no state, a unit that is no creature and a
/// removal of one stack tell nothing. The client ends a state only with a 0x880, which
/// the creature sends (`cc_state.end`).
pub fn creature_controls_ended(
  holds holds: List(lasting.Hold),
  removals removals: List(lasting.Removal),
) -> List(Effect) {
  list.filter_map(removals, fn(removal) {
    case removal {
      lasting.NodeOff(cast_id:, unit_id:) ->
        list.find(holds, fn(hold) { hold.cast_id == cast_id })
        |> result.try(fn(hold) {
          case hold.node.held_until_ms, hold.node.struck {
            Some(lasts.EndsAtMs(..)), Some(lasting.StruckCreature(life:)) ->
              Ok(CreatureControlsEnd(unit_id:, life:, cast_id:))
            _, _ -> Error(Nil)
          }
        })
      lasting.StackOff(..) -> Error(Nil)
    }
  })
}

/// The tells that end the crowd-control states a strike landed on creatures, for the nodes
/// of the cast `cast_id` that end: each node that holds a state that lasts until removed,
/// on a creature, tells that creature its cast's states end, in unit id order. A node that
/// holds only timed states tells nothing, since the creature ends those at their own time
/// (`creature_control.held`), and the push-off tells its own (`creature_controls_ended`).
/// The client ends a state only with a 0x880, which the creature sends (`cc_state.end`).
/// A state that lasts until removed ends with its node on each path that removes the node:
/// a type 80 removal, the caster's death, the caster's leaving, the creature's leaving the
/// caster's sight, and the end of the aura.
pub fn until_removed_ended(
  cast_id cast_id: Int,
  nodes nodes: List(#(Int, lasting.Node)),
) -> List(Effect) {
  list.sort(nodes, fn(first, second) { int.compare(first.0, second.0) })
  |> list.filter_map(fn(entry) {
    case { entry.1 }.held_until_ms, { entry.1 }.struck {
      Some(lasts.EndsUntilRemoved), Some(lasting.StruckCreature(life:)) ->
        Ok(CreatureControlsEnd(unit_id: entry.0, life:, cast_id:))
      _, _ -> Error(Nil)
    }
  })
}

/// The changes of the rows `effect_ids` that the cast `cast_id` holds on the unit `unit_id`
/// end, as `units_ended` has them; its other changes stay.
pub fn rows_ended(
  cast cast: State,
  cast_id cast_id: Int,
  unit_id unit_id: Int,
  effect_ids effect_ids: List(Spell4EffectsId),
) -> #(State, List(Effect)) {
  ended_where(
    cast:,
    cast_id:,
    unit_ids: fn(id) { id == unit_id },
    ending: fn(on) {
      list.contains(effect_ids, cast_state.held_source(on:).effect_id)
    },
  )
}

/// Every change the cast `cast_id` holds on a unit ends, as a persistence that stops
/// holding destroys all its nodes.
pub fn all_units_ended(
  cast cast: State,
  cast_id cast_id: Int,
) -> #(State, List(Effect)) {
  ended_where(cast:, cast_id:, unit_ids: fn(_) { True }, ending: fn(_) { True })
}

/// The funnel of every end: a waiting start of a creature on a unit `unit_ids` names has
/// its timer cancelled and tells nothing; each held change on such a unit that `ending`
/// accepts is forgotten and told ended, and the end timer of a change on a player is
/// cancelled with it, and the Proc row the caster holds for that player with it
/// (`State.procs`).
fn ended_where(
  cast cast: State,
  cast_id cast_id: Int,
  unit_ids unit_ids: fn(Int) -> Bool,
  ending ending: fn(OnUnit) -> Bool,
) -> #(State, List(Effect)) {
  let #(cast, cancels) =
    cast_state.cancel_timers(cast:, matching: fn(due) {
      case held_timer_of(due:) {
        Ok(WaitingStart(on:)) ->
          on.source.cast_id == cast_id && unit_ids(on.unit_id)
        Ok(PlayerEnd(..)) | Error(Nil) -> False
      }
    })
  let #(ended, kept) =
    dict.get(cast.on_units, cast_id)
    |> result.unwrap([])
    |> list.partition(fn(on) {
      unit_ids(cast_state.held_unit_id(on:)) && ending(on)
    })
  let on_units = case kept {
    [] -> dict.delete(cast.on_units, cast_id)
    [_, ..] -> dict.insert(cast.on_units, cast_id, kept)
  }
  let procs =
    list.fold(ended, cast.procs, fn(procs, on) {
      case on {
        HeldOnPlayer(source:, address:, ..) ->
          dict.delete(
            procs,
            cast_state.ProcHold(source:, holder: Some(address.unit_id)),
          )
        HeldOnCreature(..) -> procs
      }
    })
  let #(cast, end_cancels) =
    cast_state.cancel_timers(
      State(..cast, on_units:, procs:),
      matching: fn(due) {
        case held_timer_of(due:) {
          Ok(PlayerEnd(unit_id:, source:)) ->
            list.any(ended, fn(on) {
              cast_state.held_unit_id(on:) == unit_id
              && cast_state.held_source(on:) == source
            })
          Ok(WaitingStart(..)) | Error(Nil) -> False
        }
      },
    )
  #(
    cast,
    list.flatten([
      cancels,
      end_cancels,
      list.map(ended, fn(on) { cast_state.unit_end_told(on:) }),
    ]),
  )
}

/// The Fluff, SpellForceRemove, property modifier, forced move, struck move, cooldown,
/// Stealth, RemoveStealth, Proc, heal and ability restriction effects of the phase whose
/// gates pass against the caster, a debug line for each that cannot be decided, and the
/// rolls left. A row `told` holds no gate here and draws no roll: the strike gated it once
/// (`cast_gate.heal_told`). The effects are walked in the plan's rank order, which is the order their
/// gates are checked in, after the Proxies' and the gains', the restrictions' last
/// (`cast_gate.rolls_needed`).
pub fn lasting_applied(
  spell spell: Spell,
  phase phase: Int,
  spent spent: Option(Int),
  subject subject: prerequisite.Subject,
  told told: fn(spell_plan.Kind) -> Bool,
  rolls rolls: List(Int),
) -> #(Applied, List(Effect), List(Int)) {
  let checked =
    spell_effect.in_phase(effects: spell.effects, phase:, spent:)
    |> list.filter_map(caster_checked)
    |> list.map(fn(one) {
      case told(one.planned.kind) {
        True -> CasterChecked(..one, gates: [])
        False -> one
      }
    })
  let #(passed, logs, rolls) =
    cast_gate.gated(
      rows: checked,
      gates: fn(one: CasterChecked) { one.gates },
      what: fn(one: CasterChecked) { one.what },
      outcome: "so it is not applied",
      subject:,
      rolls:,
    )
  #(Applied(passed: list.map(passed, fn(one) { one.planned })), logs, rolls)
}

/// An effect the go checks against the caster, with its gates and what a debug line calls it.
type CasterChecked {
  CasterChecked(
    planned: spell_effect.PlannedEffect(spell_plan.Kind),
    gates: List(prerequisite.Prerequisite),
    what: String,
  )
}

/// The effect with the gates the go checks against the caster (`cast_gate.gates_checked_on_caster`)
/// and its name. An effect with no gate here is left out: a Proxy's and a gain's gates are
/// checked apart (`cast_gate.proxy_gates`, `cast_gate.gains_given`), a property modifier
/// with no life changes nothing, and a crowd-control state that does not reach the caster
/// is the strike's.
fn caster_checked(
  planned: spell_effect.PlannedEffect(spell_plan.Kind),
) -> Result(CasterChecked, Nil) {
  use gates <- result.try(cast_gate.gates_checked_on_caster(kind: planned.kind))
  use what <- result.map(effect_named(kind: planned.kind))
  CasterChecked(planned:, gates:, what:)
}

/// What a debug line calls an effect of this kind that the go checks against the caster; a
/// Proxy and a gain are named where their own gates are checked.
fn effect_named(kind kind: spell_plan.Kind) -> Result(String, Nil) {
  let named = fn(what: String, effect_id: Spell4EffectsId) {
    Ok(what <> " effect " <> int.to_string(effect_id.value))
  }
  case kind {
    spell_plan.ProxyEffect(..)
    | spell_plan.ReturnProxyEffect(..)
    | spell_plan.GainEffect(..)
    | spell_plan.DelayEffect(..) -> Error(Nil)
    spell_plan.LastingEffect(lasting: row) ->
      named("the lasting", row.effect_id)
    spell_plan.RemoveEffect(remove: row) ->
      named("the SpellForceRemove", row.effect_id)
    spell_plan.ModifierEffect(modifier: row) ->
      named("the " <> modifier_kind_named(row:), row.effect_id)
    spell_plan.ForcedMoveEffect(forced_move: row) ->
      named("the ForcedMove", row.effect_id)
    spell_plan.StruckMoveEffect(struck_move: row) ->
      named("the ForcedMove", row.effect_id)
    spell_plan.DespawnEffect(despawn: row) ->
      named("the DespawnUnit", row.effect_id)
    spell_plan.UnitStateEffect(unit_state: row) ->
      named("the UnitStateSet", row.effect_id)
    spell_plan.CooldownEffect(modifier: row) ->
      named("the ModifySpellCooldown", row.effect_id)
    spell_plan.StealthEffect(stealth: row) ->
      named("the Stealth", row.effect_id)
    spell_plan.RemoveStealthEffect(remove: row) ->
      named("the RemoveStealth", row.effect_id)
    spell_plan.ProcEffect(proc: row) -> named("the Proc", row.effect_id)
    spell_plan.HealEffect(heal: row) ->
      named("the Heal or HealShields", row.effect_id)
    spell_plan.QuestAdvanceEffect(quest_advance: row) ->
      named("the QuestAdvanceObjective", row.effect_id)
    spell_plan.ChargeGiveEffect(charge_give: row) ->
      named("the ModifyAbilityCharges", row.effect_id)
    spell_plan.SummonEffect(summon: row) ->
      named("the SummonPet", row.effect_id)
    spell_plan.MountEffect(mount: row) ->
      named("the SummonMount", row.effect_id)
    spell_plan.PetEffect(pet: row) ->
      case row.kind {
        spell_plan.VanityPet -> named("the SummonVanityPet", row.effect_id)
        spell_plan.EngineerBot | spell_plan.Fights | spell_plan.Stands ->
          named("the SummonPet", row.effect_id)
      }
    spell_plan.DismountEffect(dismount: row) ->
      named("the Disembark", row.effect_id)
    spell_plan.ControlEffect(control: row) ->
      named("the ability restriction", row.effect_id)
  }
}

/// The go's states on the caster, each with its instance id: the one a cast already holds
/// for the effect, or the next of the caster's counter.
pub fn restrictions_numbered(
  cast cast: State,
  caster caster: Caster,
  cast_id cast_id: Int,
  applied applied: Applied,
) -> #(State, List(Restricting)) {
  list.fold(
    cast_state.passed_of(applied:, as_kind: spell_plan.as_control),
    #(cast, []),
    fn(so_far, row) {
      let #(cast, numbered) = so_far
      let source = unit_properties.Source(cast_id:, effect_id: row.effect_id)
      let #(cast, restricting) = case dict.get(cast.restrictions, source) {
        Ok(held) -> #(
          cast,
          Restricting(row:, instance_id: held.instance_id, fresh: False),
        )
        Error(Nil) -> {
          let told = cast.restrictions_told + 1
          let instance_id =
            crowd_control.instance_id(
              caster_unit_id: caster.unit_id,
              count: told,
            )
          #(
            State(
              ..cast,
              restrictions: dict.insert(
                cast.restrictions,
                source,
                HeldRestriction(state: row.row.state, instance_id:),
              ),
              restrictions_told: told,
            ),
            Restricting(row:, instance_id:, fresh: True),
          )
        }
      }
      #(cast, list.append(numbered, [restricting]))
    },
  )
}

/// 0x87f to the caster and told to the map, for each state the go gave
/// (`opcode.0x87f`); a state a cast already held is not told again. A Tether on the
/// caster is told its anchor first, the caster's own unit, by a 0x881 to the caster
/// alone: the message sets the anchor of the unit the receiving client controls and
/// names no unit, so the viewers, whose clients control other units, get none
/// (`opcode.0x881`). That the anchor is the caster's own unit is a guess; no client
/// value names it.
pub fn restrictions_shown(
  restricting restricting: List(Restricting),
  cast_id cast_id: Int,
  caster caster: Caster,
) -> List(Effect) {
  restricting
  |> list.filter(fn(one) { one.fresh })
  |> list.flat_map(fn(one) {
    let state = one.row.row.state
    list.flatten([
      case state == crowd_control_state.Tether {
        True -> [
          Send(frame: cast_frame.tether_anchor_frame(
            anchor_unit_id: caster.unit_id,
          )),
        ]
        False -> []
      },
      [
        Send(frame: cast_frame.control_applied_frame(
          unit_id: caster.unit_id,
          state:,
          instance_id: one.instance_id,
        )),
        Broadcast(news: unit_news.CasterRestrictionApplied(
          cast_id:,
          state:,
          instance_id: one.instance_id,
        )),
      ],
    ])
  })
}

/// The end of each state a go holds on the caster, on a timer of its delay and duration
/// unless it lasts until removed: the client's lifetime for a CCStateSet effect is
/// `trunc(durationTime * m + 0.5)` after its delay (`0x1405d6880`, `0x1405d8770`) and the
/// client never ends the state itself, so the server's timer does, as for a state on a
/// creature. A row of duration 0 without flag 2 lives 0 ms and ends in the go's own
/// step. A later go of the cast arms the state's end again from that go; the node's end
/// or removal cancels it (`cast_proc.effects_ended`).
pub fn restrictions_armed(
  cast cast: State,
  cast_id cast_id: Int,
  restricting restricting: List(Restricting),
) -> #(State, List(Effect)) {
  list.fold(restricting, #(cast, []), fn(so_far, one) {
    let #(cast, effects) = so_far
    let source = unit_properties.Source(cast_id:, effect_id: one.row.effect_id)
    let row = one.row.row
    let #(cast, cancels) = cast_state.cancel_source_timers(cast:, source:)
    case row.lasts {
      lasts.UntilRemoved -> #(cast, list.append(effects, cancels))
      lasts.For(duration_ms:) -> {
        let #(cast, _, start) =
          cast_state.armed(
            cast:,
            due: RestrictionEnd(source:),
            after_ms: row.delay_ms + duration_ms,
          )
        #(cast, list.flatten([effects, cancels, [start]]))
      }
    }
  })
}

/// The state the effect `source` gave the caster ends with its row, ahead of its cast's
/// node: 0x880 to the caster and told to the map. A state no longer held, because
/// the node ended or was taken off first, or the caster died or left, ends nothing.
pub fn restriction_ended(
  cast cast: State,
  source source: unit_properties.Source,
) -> #(State, List(Effect)) {
  case dict.get(cast.restrictions, source) {
    Error(Nil) -> #(cast, [])
    Ok(held) -> #(
      State(..cast, restrictions: dict.delete(cast.restrictions, source)),
      restrictions_ended(held: [#(source, held)], cast_id: source.cast_id),
    )
  }
}

/// 0x880 to the caster and told to the map, for each state the
/// cast `cast_id` held, in effect id order (`opcode.0x880`).
pub fn restrictions_ended(
  held held: List(#(unit_properties.Source, HeldRestriction)),
  cast_id cast_id: Int,
) -> List(Effect) {
  held
  |> list.sort(fn(first, second) {
    int.compare({ first.0 }.effect_id.value, { second.0 }.effect_id.value)
  })
  |> list.flat_map(fn(entry) {
    let restriction = entry.1
    [
      Send(frame: cast_frame.control_ended_frame(
        unit_id: cast_state.caster_of(cast_id:),
        state: restriction.state,
        cast_id:,
        instance_id: restriction.instance_id,
      )),
      Broadcast(news: unit_news.CasterRestrictionEnded(
        state: restriction.state,
        cast_id:,
        instance_id: restriction.instance_id,
      )),
    ]
  })
}

/// What the row's effect type is called in a log line.
pub fn modifier_kind_named(row row: spell_plan.PropertyModifier) -> String {
  case row.armor, row.change {
    Some(..), _ -> "ModifyInterruptArmor"
    None, spell_plan.AbsorbChange(..) -> "Absorption"
    None, spell_plan.LookChange(..) -> "DisguiseOutfit"
    None, spell_plan.PropertyChange(..) | None, spell_plan.StruckChange(..) ->
      "UnitPropertyModifier or UnitPropertyConversion"
  }
}

/// Whether a cooldown row is kept for the cooldowns that start after it takes effect:
/// its lifetime (delay plus durationTime, the larger of the two for a spell with the
/// record flag 0x10000000) ends after its start, or never ends (flags bit 2). Any other
/// row acts once at its start (`0x14046b7f0`, `opcode.0x7f4.effect_time`). Every row
/// aimed at the caster gives its node the lifetime, kept or not.
pub fn cooldown_kept(
  row row: spell_plan.CooldownModifier,
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
) -> Bool {
  case lasting.lifetime_of(row: row.row, longer_of_delay_and_duration:) {
    None -> True
    Some(lifetime_ms) -> lifetime_ms > row.row.delay_ms
  }
}

/// The crowd-control states the units of a go took, each with its unit, in the order
/// of the units.
pub fn controls_landed(
  struck struck: List(Struck),
) -> List(#(strike_tell.ControlLanded, Int)) {
  list.flat_map(struck, fn(one) {
    case one {
      Hit(unit_id:, controls:, ..) | Immune(unit_id:, controls:, ..) ->
        list.map(controls, fn(control) { #(control, unit_id) })
      Deflected(..) -> []
    }
  })
}

/// The property modifiers a go applies, each armed from this go: the modifier of an
/// earlier go of the cast is armed again, its timers cancelled and started anew; a row
/// with no delay starts in this step, any other on a timer of its delay, and one that
/// does not last until removed ends on a timer after its delay and duration. A change told to
/// another player ends on a timer at its row's life, which for a row that lasts until removed
/// is the end of the aura the cast is (`started_ms`, `lasting.row_life`). After the rows
/// the go tells a player, one `OtherPlayerCastWent` for each such player follows, so the
/// player holds every row of the go when it starts the cast for its viewers.
pub fn modifiers_armed(
  cast cast: State,
  cast_id cast_id: Int,
  caster caster: Caster,
  passed_in passed_in: Option(Float),
  aimed aimed: Aimed,
  struck struck: List(Struck),
  spell spell: Spell,
  press_target press_target: Option(Int),
  started_ms started_ms: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, effects, told) =
    list.fold(
      cast_state.rows_reached(reached: aimed.reached, as_kind: placed_of),
      #(cast, [], []),
      fn(so_far, found) {
        let #(cast, effects, told) = so_far
        let #(entry, placed) = found
        let player = dict.get(caster.players_in_sight, entry.unit_id)
        let #(cast, more, newly_told) = case placed {
          PlacedProc(row:) ->
            proc_armed(
              cast:,
              cast_id:,
              row:,
              unit_id: entry.unit_id,
              player:,
              caster:,
              spell:,
              started_ms:,
              now_ms:,
            )
          PlacedModifier(row:) ->
            modifier_armed(
              cast:,
              cast_id:,
              caster:,
              passed_in:,
              row:,
              unit_id: entry.unit_id,
              player:,
              struck:,
              spell:,
              started_ms:,
              now_ms:,
            )
          PlacedState(row:) ->
            case
              player,
              cast_gate.state_shows(
                row:,
                unit_id: entry.unit_id,
                caster:,
                struck:,
                press_target:,
                aura_ends_ms: spell_plan.aura_ends_ms(spell:, started_ms:),
                ends_with_holder: spell_plan.ends_with_holder(spell:),
                go_ms: now_ms,
              )
            {
              Ok(address), True ->
                told_player(
                  armed: player_change_armed(
                    cast:,
                    cast_id:,
                    effect_id: row.effect_id,
                    life: row.row,
                    address:,
                    change: player_change.Shows,
                    spell:,
                    started_ms:,
                    now_ms:,
                  ),
                  address:,
                )
              Ok(_), False | Error(Nil), _ -> untold(armed: #(cast, []))
            }
        }
        let told = case newly_told {
          Some(address) ->
            case list.contains(told, address) {
              True -> told
              False -> list.append(told, [address])
            }
          None -> told
        }
        #(cast, list.append(effects, more), told)
      },
    )
  #(
    cast,
    list.append(
      effects,
      list.map(told, fn(address) {
        cast_state.OtherPlayerCastWent(address:, cast_id:)
      }),
    ),
  )
}

/// A row of a go that is put on a player or kept by the caster: a modifier row, a Proc row,
/// or a row that only keeps a state, which a player is listed.
type Placed {
  PlacedModifier(row: spell_plan.PropertyModifier)
  PlacedProc(row: spell_plan.ProcRow)
  PlacedState(row: spell_plan.Lasting)
}

fn placed_of(kind kind: spell_plan.Kind) -> Result(Placed, Nil) {
  case
    spell_plan.as_modifier(kind:),
    spell_plan.as_proc(kind:),
    spell_plan.as_lasting(kind:)
  {
    Ok(row), _, _ -> Ok(PlacedModifier(row:))
    _, Ok(row), _ -> Ok(PlacedProc(row:))
    _, _, Ok(row) -> Ok(PlacedState(row:))
    Error(Nil), Error(Nil), Error(Nil) -> Error(Nil)
  }
}

/// A modifier row a go reached on a unit: a change on another player is told to that player
/// with an end of its own, one on the caster is held by the caster, and one on a creature the
/// round struck by its node. A look and a property change without armor are the caster's alone.
fn modifier_armed(
  cast cast: State,
  cast_id cast_id: Int,
  caster caster: Caster,
  passed_in passed_in: Option(Float),
  row row: spell_plan.PropertyModifier,
  unit_id unit_id: Int,
  player player: Result(PlayerAddress, Nil),
  struck struck: List(Struck),
  spell spell: Spell,
  started_ms started_ms: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect), Option(PlayerAddress)) {
  let source = unit_properties.Source(cast_id:, effect_id: row.effect_id)
  let row = factored(row:, caster:, passed_in:)
  case row.change {
    spell_plan.StruckChange(modifier:, ..) ->
      case player {
        Ok(address) ->
          told_player(
            armed: player_change_armed(
              cast:,
              cast_id:,
              effect_id: row.effect_id,
              life: row.row,
              address:,
              change: player_change.Applies(player_change.Property(modifier:)),
              spell:,
              started_ms:,
              now_ms:,
            ),
            address:,
          )
        Error(Nil) if unit_id == caster.unit_id ->
          untold(armed: caster_modifier_armed(
            cast:,
            row:,
            source:,
            change: HeldChange(player_change.Property(modifier:)),
          ))
        Error(Nil) ->
          untold(armed: creature_modifier_armed(
            cast:,
            cast_id:,
            row:,
            modifier:,
            unit_id:,
            struck:,
          ))
      }
    spell_plan.PropertyChange(modifier:) ->
      case player, row.armor {
        Ok(address), Some(_) ->
          told_player(
            armed: player_change_armed(
              cast:,
              cast_id:,
              effect_id: row.effect_id,
              life: row.row,
              address:,
              change: player_change.Applies(player_change.Property(modifier:)),
              spell:,
              started_ms:,
              now_ms:,
            ),
            address:,
          )
        Ok(_), None ->
          panic as "a property change without armor is aimed at the caster alone (spell_plan.modifier_aim), and the caster is not among the other players in its sight"
        Error(Nil), _ ->
          untold(armed: caster_modifier_armed(
            cast:,
            row:,
            source:,
            change: HeldChange(player_change.Property(modifier:)),
          ))
      }
    spell_plan.LookChange(disguise:) ->
      untold(armed: caster_modifier_armed(
        cast:,
        row:,
        source:,
        change: Look(disguise:),
      ))
    spell_plan.AbsorbChange(absorption:) -> {
      // An absorb's pool is worked out at the go from the caster as it stood before
      // the go's own effects, as a shield heal's amount is (`cast_heal.healed_on`).
      let pool =
        player_change.Absorb(
          amount: damage.amount_on_caster(
            formula: absorption.formula,
            caster: cast_heal.on_caster_of(caster:, passed_in:),
          ),
          mask: absorption.mask,
        )
      case player {
        Ok(address) ->
          told_player(
            armed: player_change_armed(
              cast:,
              cast_id:,
              effect_id: row.effect_id,
              life: row.row,
              address:,
              change: player_change.Applies(pool),
              spell:,
              started_ms:,
              now_ms:,
            ),
            address:,
          )
        Error(Nil) ->
          untold(armed: caster_modifier_armed(
            cast:,
            row:,
            source:,
            change: HeldChange(pool),
          ))
      }
    }
  }
}

/// The row with the amount of its factor added to its change's flat amount, worked out at the
/// go from the caster as it stood before the go's own effects, as an absorb pool is (the
/// passed-in value is the cast's own when it has one). The amount is held as a 32-bit float,
/// not rounded or clamped (the server's choice; `Spell4Effects.effectType.11.change`).
fn factored(
  row row: spell_plan.PropertyModifier,
  caster caster: Caster,
  passed_in passed_in: Option(Float),
) -> spell_plan.PropertyModifier {
  case row.factor {
    None -> row
    Some(factor) -> {
      let amount =
        damage.modifier_value(
          factor:,
          caster: cast_heal.on_caster_of(caster:, passed_in:),
        )
      let with_amount = fn(modifier) {
        case modifier {
          unit_properties.Change(flat:, ..) ->
            unit_properties.Change(
              ..modifier,
              flat: float32.sum(left: flat, right: amount),
            )
          unit_properties.Conversion(..) -> modifier
        }
      }
      spell_plan.PropertyModifier(..row, change: case row.change {
        spell_plan.PropertyChange(modifier:) ->
          spell_plan.PropertyChange(with_amount(modifier))
        spell_plan.StruckChange(modifier:, aim:) ->
          spell_plan.StruckChange(modifier: with_amount(modifier), aim:)
        spell_plan.LookChange(..) | spell_plan.AbsorbChange(..) -> row.change
      })
    }
  }
}

/// A Proc row a go reached on a unit: the caster's own row is held by the caster itself
/// (`cast_proc.procs_held`), and a row on another player is told to that player as a change that
/// applies nothing (`player_change.Awaits`) with an end of its own, and held by the caster for
/// that player. A later go of the cast keeps the fires of the entry it holds.
fn proc_armed(
  cast cast: State,
  cast_id cast_id: Int,
  row row: spell_plan.ProcRow,
  unit_id unit_id: Int,
  player player: Result(PlayerAddress, Nil),
  caster caster: Caster,
  spell spell: Spell,
  started_ms started_ms: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect), Option(PlayerAddress)) {
  case unit_id == caster.unit_id, player {
    True, _ | False, Error(Nil) -> untold(armed: #(cast, []))
    False, Ok(address) -> {
      let #(cast, effects) =
        player_change_armed(
          cast:,
          cast_id:,
          effect_id: row.effect_id,
          life: row.row,
          address:,
          change: player_change.Awaits(trigger: row.trigger),
          spell:,
          started_ms:,
          now_ms:,
        )
      let hold =
        cast_state.ProcHold(
          source: unit_properties.Source(cast_id:, effect_id: row.effect_id),
          holder: Some(address.unit_id),
        )
      let cast =
        State(
          ..cast,
          procs: dict.upsert(cast.procs, hold, fn(found) {
            case found {
              Some(already) -> already
              None -> cast_state.HeldProc(row:, fires_ms: [])
            }
          }),
        )
      told_player(armed: #(cast, effects), address:)
    }
  }
}

/// A change armed on a player, with the player it was told to.
fn told_player(
  armed armed: #(State, List(Effect)),
  address address: PlayerAddress,
) -> #(State, List(Effect), Option(PlayerAddress)) {
  #(armed.0, armed.1, Some(address))
}

/// A change armed on the caster or a creature, which tells no player.
fn untold(
  armed armed: #(State, List(Effect)),
) -> #(State, List(Effect), Option(PlayerAddress)) {
  #(armed.0, armed.1, None)
}

/// A property modifier on a creature the go struck, armed from this go: the modifier
/// of an earlier go on the same creature is armed again; a row with no delay starts in
/// this step and any other on a timer of its delay. It has no timer of its end: it ends
/// with the cast's node on the creature (`units_ended`).
fn creature_modifier_armed(
  cast cast: State,
  cast_id cast_id: Int,
  row row: spell_plan.PropertyModifier,
  modifier modifier: unit_properties.Modifier,
  unit_id unit_id: Int,
  struck struck: List(Struck),
) -> #(State, List(Effect)) {
  case cast_gate.creature_hit(struck:, unit_id:) {
    Error(Nil) -> #(cast, [])
    Ok(life) -> {
      let on =
        OnCreature(
          unit_id:,
          life:,
          source: unit_properties.Source(cast_id:, effect_id: row.effect_id),
        )
      let #(cast, cancels) = target_start_cancelled(cast:, on:)
      case row.row.delay_ms > 0 {
        True -> {
          let #(cast, _, start) =
            cast_state.armed(
              cast:,
              due: TargetModifierStart(on:, modifier:),
              after_ms: row.row.delay_ms,
            )
          #(cast, list.append(cancels, [start]))
        }
        False -> {
          let #(cast, starting) = target_modifier_started(cast:, on:, modifier:)
          #(cast, list.append(cancels, starting))
        }
      }
    }
  }
}

/// A change on the player the press named, armed from this go: the cast tells the player's
/// connection the change at once (`OtherPlayerChangeStarts`) and keeps it in `on_units` with
/// the address it was told by, ending it with the cast's node on the player or on a timer of
/// its own at the row's life (`PlayerChangeEnd`): the delay plus duration of a timed row, the
/// aura's end for a row that lasts until removed. The timer is what ends a change that outlives
/// the caster's sight. A change of the same source told before is told again and its end
/// timer replaced; the changes of an earlier cast of the same stack that no node holds any
/// more end first (`kept_pushed_off`).
fn player_change_armed(
  cast cast: State,
  cast_id cast_id: Int,
  effect_id effect_id: Spell4EffectsId,
  life life: lasting.LastingRow,
  address address: PlayerAddress,
  change change: player_change.Told,
  spell spell: Spell,
  started_ms started_ms: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let source = unit_properties.Source(cast_id:, effect_id:)
  let sight = held_changes.sight_of(outlives_caster: spell.outlives_caster)
  let on =
    HeldOnPlayer(
      source:,
      address:,
      sight:,
      spell4_id: spell.spell4_id,
      stack: spell.stack,
      started_ms: now_ms,
    )
  // The gate landed the row, so it has a life: its own, the aura's end for a row that lasts
  // until removed, or none in a spell whose end takes it off (`cast_gate.player_hold`).
  let assert Ok(effect) =
    unit_casts.held_effect_of(
      effect_id:,
      row: life,
      longer_of_delay_and_duration: spell.longer_of_delay_and_duration,
      go_ms: now_ms,
    )
    as "a row landed on a player has no delay and a life (cast_gate.player_row)"
  let ends_ms = case
    lasting.row_life(
      row: life,
      longer_of_delay_and_duration: spell.longer_of_delay_and_duration,
      aura_ends_ms: spell_plan.aura_ends_ms(spell:, started_ms:),
      go_ms: now_ms,
    )
  {
    lasting.EndsAt(ms:) -> Some(ms)
    lasting.UntilRemoved -> None
    lasting.NoLife -> panic as "a row landed on a player has a life"
  }
  // A field's change is told with the field's end: a unit that walks in late holds it for the
  // time the field has left, and one create of that unit lists it so. A state's mark changes
  // nothing and is told as the caster's node lists it.
  let effect = case spell_plan.is_field(spell:), ends_ms, change {
    _, _, player_change.Shows | True, None, _ | False, _, _ -> effect
    True, Some(ms), _ ->
      unit_casts.HeldEffect(..effect, ends: unit_casts.EndsAt(ms:))
  }
  let #(cast, pushed) = kept_pushed_off(cast:, cast_id:, on:)
  let #(cast, cancels) =
    cast_state.cancel_timers(cast:, matching: fn(due) {
      held_timer_of(due:) == Ok(PlayerEnd(unit_id: address.unit_id, source:))
    })
  let cast = held_on(cast:, cast_id:, on:)
  let #(cast, ending) = case ends_ms {
    None -> #(cast, [])
    Some(ms) -> {
      let #(cast, _, ending) =
        cast_state.armed(
          cast:,
          due: PlayerChangeEnd(unit_id: address.unit_id, source:),
          after_ms: ms - now_ms,
        )
      #(cast, [ending])
    }
  }
  #(
    cast,
    list.flatten([
      pushed,
      cancels,
      [
        OtherPlayerChangeStarts(
          address:,
          source:,
          change:,
          sight:,
          spell4_id: spell.spell4_id,
          effect:,
        ),
      ],
      ending,
    ]),
  )
}

/// The changes of the caster's earlier casts on the player `on` names that the stack rule of
/// its spell pushes off, as a node pushed off ends the changes it holds
/// (`lasting.own_pushed_off`): a change a cast kept after the caster lost sight of the
/// player is held by no node, so the push off of nodes cannot find it. The casts with a live
/// node on the player count against the cap here as the kept ones do, and the push off of a
/// cast with a live node is that path's alone (`lasting.own_pushed_off` names both in one call). A change on a creature pushes none off.
fn kept_pushed_off(
  cast cast: State,
  cast_id cast_id: Int,
  on on: OnUnit,
) -> #(State, List(Effect)) {
  case on {
    HeldOnCreature(..) -> #(cast, [])
    HeldOnPlayer(address:, spell4_id:, stack:, ..) -> {
      let unit_id = address.unit_id
      let #(holds, kept) = others_on(cast:, cast_id:, unit_id:)
      list.fold(
        lasting.own_pushed_off(holds:, kept:, spell4_id:, stack:, unit_id:).1,
        #(cast, []),
        fn(so_far, old_cast_id) {
          let #(cast, effects) = so_far
          let #(cast, ended) =
            ended_where(
              cast:,
              cast_id: old_cast_id,
              unit_ids: fn(id) { id == unit_id },
              ending: fn(_) { True },
            )
          #(cast, list.append(effects, ended))
        },
      )
    }
  }
}

/// What the caster's casts other than `cast_id` hold on the player `unit_id`, as the stack rule
/// reads it: their live and lingering nodes there, and the casts that hold a change there and
/// no node (`lasting.own_pushed_off`).
pub fn others_on(
  cast cast: State,
  cast_id cast_id: Int,
  unit_id unit_id: Int,
) -> #(List(lasting.Hold), List(lasting.StackedCast)) {
  let holds =
    list.filter(cast_state.holds_on(cast:, unit_id:), fn(hold) {
      hold.cast_id != cast_id
    })
  let kept =
    list.filter_map(dict.to_list(cast.on_units), fn(entry) {
      let #(held_cast_id, entries) = entry
      use <- bool.guard(
        when: held_cast_id == cast_id
          || list.any(holds, fn(hold) { hold.cast_id == held_cast_id }),
        return: Error(Nil),
      )
      list.find_map(entries, fn(held) {
        case held {
          HeldOnPlayer(address:, spell4_id:, stack:, started_ms:, ..)
            if address.unit_id == unit_id
          ->
            Ok(lasting.StackedCast(
              cast_id: held_cast_id,
              spell4_id:,
              stack:,
              started_ms:,
            ))
          _ -> Error(Nil)
        }
      })
    })
  #(holds, kept)
}

/// The end timer of the change `source` holds on the player `unit_id` fired: the change
/// ends, told once; a change that ended before, by the node's end or any other path, is not
/// told again.
pub fn player_change_ended(
  cast cast: State,
  unit_id unit_id: Int,
  source source: unit_properties.Source,
) -> #(State, List(Effect)) {
  ended_where(
    cast:,
    cast_id: source.cast_id,
    unit_ids: fn(id) { id == unit_id },
    ending: fn(on) { cast_state.held_source(on:) == source },
  )
}

/// The creatures a go throws: each struck move among the effects the go `reached` (a struck
/// move of the phase whose caster gates passed with a creature its aim names that the round
/// `Hit` and that passes its target gate, `cast.aimed_at`), in the row then the unit order of `cast_gate.units_aimed_at`. A row with no delay tells the creature
/// `ForcedMoveStarts` in this step; any other arms a `ForcedMoveStart` timer for the go
/// plus its delay; each go's throw is its own, so a later go of the cast leaves an
/// earlier go's waiting throw to start. A unit that is not a `HitCreature` of the
/// round is not thrown (a deflected one included, as for a property modifier), and neither
/// is the caster or another player (the server moves no other player).
pub fn struck_moves_armed(
  cast cast: State,
  cast_id cast_id: Int,
  reached reached: List(Reached),
  struck struck: List(Struck),
) -> #(State, List(Effect)) {
  list.fold(
    cast_state.rows_reached(reached:, as_kind: spell_plan.as_struck_move),
    #(cast, []),
    fn(so_far, found) {
      let #(cast, effects) = so_far
      let #(entry, row) = found
      let #(cast, more) =
        struck_move_armed(
          cast:,
          cast_id:,
          row:,
          unit_id: entry.unit_id,
          struck:,
        )
      #(cast, list.append(effects, more))
    },
  )
}

/// The creatures a go removes: each despawn among the effects the go `reached` (a DespawnUnit
/// row of the phase whose caster gates passed, with a creature its aim names that the round
/// `Hit` and that passes its target gate, `cast.aimed_at`), in the row then the unit order of
/// `cast_gate.units_aimed_at`, each told `CreatureDespawns` in this step, whatever its delay:
/// the creature owns the delay (genesis_prime/unit/creature/creature `Despawn`), so no timer of
/// the cast is armed and the caster's leaving or dying changes nothing. The delay runs from
/// `went_at_ms`, the go's own time, not from the opening of the strike round, which comes
/// earlier by up to the round's deadline. The effects come after the go's frames, beside
/// the throws'.
///
/// A unit that is not a `HitCreature` of the round is not removed (a deflected one included,
/// as it is not thrown), and neither is the caster or another player. Both are server
/// guesses: the client's tables say what a DespawnUnit row is aimed at but not what a
/// deflected strike or a player does with it, so a deflected creature stays and no player
/// is removed.
///
/// ```
/// cast.went: Send(go 0x7f4), Broadcast(CastWent)
///   for each despawn row reached on a unit the round Hit as a creature (HitCreature):
///     CreatureDespawns(unit, life, went_at_ms = go time, delay_ms)
///   the connection tells the creature Despawn(delay_ms, went_at_ms), through its map
///     ─▶ creature.Despawn
/// ```
///
/// | If | Then |
/// |---|---|
/// | the creature never answers by the round's deadline, or refuses | the unit is left out of the round, so it is not `Hit`: no tell |
/// | the go is cancelled during the round | `went` finds no live cast and writes and tells nothing: no tell |
/// | the caster apply prerequisite or the target gate fails | the row is not in `reached`: no tell |
/// | the row aims at the caster alone, or a player stands in its area | units are creatures only: no tell, and no 0x355 for a player (a server guess) |
/// | the row aims at a static object | the object is not a creature, so it is not selected: no tell |
pub fn despawns_told(
  cast _cast: State,
  reached reached: List(Reached),
  struck struck: List(Struck),
  went_at_ms went_at_ms: Int,
) -> List(Effect) {
  list.flat_map(
    cast_state.rows_reached(reached:, as_kind: spell_plan.as_despawn),
    fn(found) {
      let #(entry, row) = found
      case cast_gate.creature_hit(struck:, unit_id: entry.unit_id) {
        Error(Nil) -> []
        Ok(life) -> [
          CreatureDespawns(
            unit_id: entry.unit_id,
            life:,
            went_at_ms:,
            delay_ms: row.delay_ms,
          ),
        ]
      }
    },
  )
}

/// The creatures a go holds unit states on: each unit state among the effects the go
/// `reached` (a UnitStateSet row of the phase whose caster gates passed, with a creature its
/// aim names that the round `Hit` and that passes its target gate, `cast.aimed_at`), in the
/// row then the unit order of `cast_gate.units_aimed_at`, grouped by creature: each is told
/// one `CreatureHoldsUnitStates` in this step with its rows in row order, whatever their
/// delays, as `despawns_told` tells a despawn: the creature owns the end of each state
/// (genesis_prime/unit/creature/creature_unit_state), so no timer of the cast is armed and the
/// caster's leaving or dying changes nothing. The delay runs from `went_at_ms`, the go's own
/// time. The effects come after the go's frames, beside the despawns'.
///
/// A unit that is not a `HitCreature` of the round holds no state (a deflected one included),
/// and neither does the caster or another player. A creature the round answered `Immune`
/// (a guard, or a held state that blocks hostile effects) still holds the go's states, the
/// way `cast_gate.creature_hit` counts it: the strike's refusal does not stop the go's
/// own state rows. All three are server guesses: the client reads no row of this type.
///
/// ```
/// cast.went: Send(go 0x7f4), Broadcast(CastWent)
///   for each creature the round Hit (HitCreature) that a unit state row reached:
///     CreatureHoldsUnitStates(unit, life, went_at_ms = go time,
///                             rows = Row(state, delay_ms, duration_ms) in row order)
///   the connection tells the creature UnitStates(rows, went_at_ms), through its map
///     ─▶ creature.UnitStates
/// ```
///
/// | If | Then |
/// |---|---|
/// | the creature never answers by the round's deadline, or refuses | the unit is left out of the round, so it is not `Hit`: no tell |
/// | the go is cancelled during the round | `went` finds no live cast and writes and tells nothing: no tell |
/// | the caster apply prerequisite or the target gate fails | the row is not in `reached`: no tell |
/// | the row aims at the caster alone, or a player stands in its area | units are creatures only: no tell (the row is left out by the plan for the caster alone) |
/// | the row lasts until removed in a spell that never ends, or is behind a persistence prerequisite | the plan leaves it out by name: no tell |
/// | the round answered the creature `Immune` | the creature is told the rows all the same, a server guess |
/// | two rows of one go reach one creature | one tell with both rows, in row order |
pub fn unit_states_told(
  cast _cast: State,
  reached reached: List(Reached),
  struck struck: List(Struck),
  went_at_ms went_at_ms: Int,
) -> List(Effect) {
  let held =
    list.filter_map(
      cast_state.rows_reached(reached:, as_kind: spell_plan.as_unit_state),
      fn(found) {
        let #(entry, row) = found
        use life <- result.map(cast_gate.creature_hit(
          struck:,
          unit_id: entry.unit_id,
        ))
        #(entry.unit_id, life, row.row)
      },
    )
  list.unique(list.map(held, fn(row) { row.0 }))
  |> list.filter_map(fn(unit_id) {
    let mine = list.filter(held, fn(row) { row.0 == unit_id })
    case mine {
      [#(_, life, _), ..] ->
        Ok(CreatureHoldsUnitStates(
          unit_id:,
          life:,
          went_at_ms:,
          rows: list.map(mine, fn(row) { row.2 }),
        ))
      [] -> Error(Nil)
    }
  })
}

/// The throw of one row on one unit its aim names: nothing unless the round `Hit` the
/// unit as a creature, then the start its delay makes.
fn struck_move_armed(
  cast cast: State,
  cast_id cast_id: Int,
  row row: spell_plan.StruckMove,
  unit_id unit_id: Int,
  struck struck: List(Struck),
) -> #(State, List(Effect)) {
  case cast_gate.creature_hit(struck:, unit_id:) {
    Error(Nil) -> #(cast, [])
    Ok(life) -> {
      let on =
        OnCreature(
          unit_id:,
          life:,
          source: unit_properties.Source(cast_id:, effect_id: row.effect_id),
        )
      case row.delay_ms > 0 {
        True -> {
          let #(cast, _, start) =
            cast_state.armed(
              cast:,
              due: ForcedMoveStart(on:, move: row.move),
              after_ms: row.delay_ms,
            )
          #(cast, [start])
        }
        False -> throw_started(cast:, on:, move: row.move)
      }
    }
  }
}

/// The delay of a throw ran out, or it has none: the cast tells the creature `on` names,
/// of the life the go struck, `ForcedMoveStarts`. A node of the cast that ended first has
/// cancelled the timer, so nothing is asked of the node here.
pub fn throw_started(
  cast cast: State,
  on on: OnCreature,
  move move: forced_move.Move,
) -> #(State, List(Effect)) {
  #(cast, [ForcedMoveStarts(unit_id: on.unit_id, life: on.life, move:)])
}

/// The start timer of the modifier `on` names cancelled, whichever go armed it.
fn target_start_cancelled(
  cast cast: State,
  on on: OnCreature,
) -> #(State, List(Effect)) {
  cast_state.cancel_timers(cast:, matching: fn(due) {
    case held_timer_of(due:) {
      Ok(WaitingStart(on: waiting)) ->
        waiting.unit_id == on.unit_id && waiting.source == on.source
      Ok(PlayerEnd(..)) | Error(Nil) -> False
    }
  })
}

/// A timer that waits on a change held on a unit other than the caster.
type HeldTimer {
  /// The start of a modifier or throw on a creature, after its delay.
  WaitingStart(on: OnCreature)
  /// The end of a change on a player, after the row's duration. It is not one of
  /// `cast_state.source_of`'s timers: an absorb aimed at the caster and the primary target
  /// gives the caster's change and the player's the same source, so the caster's node
  /// ending (`effects_ended`) would cancel the player's end timer.
  PlayerEnd(unit_id: Int, source: unit_properties.Source)
}

/// The change a timer waits on, none for any other timer.
fn held_timer_of(due due: Due) -> Result(HeldTimer, Nil) {
  case due {
    TargetModifierStart(on:, ..) | ForcedMoveStart(on:, ..) ->
      Ok(WaitingStart(on:))
    PlayerChangeEnd(unit_id:, source:) -> Ok(PlayerEnd(unit_id:, source:))
    Go(..)
    | Finish(..)
    | StartChild(..)
    | NodesEnd(..)
    | FieldLook(..)
    | StateEnd(..)
    | ModifierStart(..)
    | ModifierEnd(..)
    | RestrictionEnd(..)
    | CooldownModifierStarts(..)
    | CooldownModifierEnds(..)
    | ProcDue(..)
    | QuestAdvanceDue(..)
    | DrainDue(..)
    | StartHeld
    | RepeatHeld
    | WindowEnd(..)
    | ChargeStep(..)
    | ChargeLevel(..)
    | Tick(..) -> Error(Nil)
  }
}

/// A property modifier on the caster, armed from this go: the modifier of an earlier
/// go of the cast is armed again, its timers cancelled and started anew; a row with no
/// delay starts in this step, any other on a timer of its delay, and one that does not
/// last until removed ends on a timer after its delay and duration.
fn caster_modifier_armed(
  cast cast: State,
  row row: spell_plan.PropertyModifier,
  source source: unit_properties.Source,
  change change: CasterChange,
) -> #(State, List(Effect)) {
  {
    let #(cast, cancels) = cast_state.cancel_source_timers(cast:, source:)
    let #(cast, starting) = case row.row.delay_ms > 0 {
      True -> {
        let #(cast, _, start) =
          cast_state.armed(
            cast:,
            due: ModifierStart(source:, change:),
            after_ms: row.row.delay_ms,
          )
        #(cast, [start])
      }
      False -> #(cast, [CasterChangeStarts(source:, change:)])
    }
    let #(cast, ending) = case row.row.lasts {
      lasts.UntilRemoved -> #(cast, [])
      lasts.For(duration_ms:) -> {
        let #(cast, _, start) =
          cast_state.armed(
            cast:,
            due: ModifierEnd(source:),
            after_ms: row.row.delay_ms + duration_ms,
          )
        #(cast, [start])
      }
    }
    #(cast, list.flatten([cancels, starting, ending]))
  }
}

/// The modifier rows of a spell that change the caster: the rows aimed at struck units
/// are the creature's (`units_ended`), except a struck-unit row whose aim names the primary
/// target, which a press at oneself puts on the caster, or names the area of a spell that
/// counts its caster. That row is listed for every press:
/// where the press named another player, the end told for the caster finds no change of the
/// caster's to end, and the timers that end cancels are the caster's own
/// (`cast_state.waits_for_caster_change`), never a creature's delayed start.
pub fn caster_rows(spell spell: Spell) -> List(spell_plan.PropertyModifier) {
  spell_plan.payloads(spell:, as_kind: spell_plan.as_modifier)
  |> list.filter(fn(row) {
    case row.change {
      spell_plan.StruckChange(..) -> {
        let aim = spell_plan.modifier_aim(modifier: row)
        spell_plan.reaches_primary_target(aim:)
        || {
          spell_plan.reaches_area(aim:)
          && target_mechanic.counts_caster(
            flags: spell.targeting.mechanics_flags,
          )
        }
      }
      spell_plan.PropertyChange(..)
      | spell_plan.LookChange(..)
      | spell_plan.AbsorbChange(..) -> True
    }
  })
}

/// What the lasting effects of a cast do not do.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Casting",
      missing: "A crowd-control state with a timer that a creature holds when its cast's node leaves it by a type 80 removal, the caster's death, the caster's leaving or the creature's leaving the caster's sight: the creature holds the state to its timer, as only a push off by the stack rule takes it with it.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "The combat-log line that tells the caster a crowd-control state that lasts until removed ended: it has no end time, so no end line is armed for it.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "The stacking of the property modifiers that different casters put on one creature is decided by the creature's ledger only for a spell of a stack group (a declined stack drops its controls); a modifier of a spell with no group is kept by its caster, so two casters' modifiers both count.",
    ),
  ]
}
