//// The messages the cast rule writes to the client and the frames it tells the viewers: a cast starting, going and finishing, a refusal, ticks, removed targets, crowd control and the combat log.
////
//// - **The cast bar and cooldowns** are the client's own: 0x7fd and 0x7ff start
////   the caster's global cooldown (`0x14046afc0`, kinds 0 and 1), and a go starts
////   the spell's own (`0x14046b1e0`), so the server sends no 0x804. The server
////   keeps the same, to refuse what the client would: the global cooldown from the
////   accept for the SpellCoolDown time, the spell's own where its method says
////   (`spell_plan.CooldownStart`, `0x14053e5a0`), the child casts none (kind 3).

import genesis_prime/data/message/ability_charges.{AbilityCharges}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/combat_log.{CombatLog}
import genesis_prime/data/message/combat_log_cc_state.{CombatLogCcState}
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/combat_log_immunity.{CombatLogImmunity}
import genesis_prime/data/message/combat_log_interrupted.{CombatLogInterrupted}
import genesis_prime/data/message/combat_log_modify_interrupt_armor.{
  CombatLogModifyInterruptArmor,
}
import genesis_prime/data/message/combat_log_transference.{
  type CombatLogTransference, CombatLogTransference,
}
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/crowd_control_result
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/miss_reason
import genesis_prime/data/message/spell_cast_confirmed.{SpellCastConfirmed}
import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription,
}
import genesis_prime/data/message/spell_effect_damage.{SpellEffectDamage}
import genesis_prime/data/message/spell_effect_info.{SpellEffectInfo}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_effect_tick.{type SpellEffectTick}
import genesis_prime/data/message/spell_failed.{SpellFailed}
import genesis_prime/data/message/spell_finished.{SpellFinished}
import genesis_prime/data/message/spell_go.{type SpellGo, SpellGo}
import genesis_prime/data/message/spell_miss.{SpellMiss}
import genesis_prime/data/message/spell_missed.{type SpellMissed, SpellMissed}
import genesis_prime/data/message/spell_stack_removed.{type SpellStackRemoved}
import genesis_prime/data/message/spell_started.{type SpellStarted, SpellStarted}
import genesis_prime/data/message/spell_target_info.{
  type SpellTargetInfo, SpellTargetInfo,
}
import genesis_prime/data/message/spell_targets_removed.{
  type SpellTargetsRemoved,
}
import genesis_prime/data/message/spell_threshold_closed.{SpellThresholdClosed}
import genesis_prime/data/message/spell_threshold_index.{SpellThresholdIndex}
import genesis_prime/data/message/spell_threshold_opened.{SpellThresholdOpened}
import genesis_prime/data/message/transference_heal.{type TransferenceHeal}
import genesis_prime/data/message/unit_cc_state_applied.{UnitCcStateApplied}
import genesis_prime/data/message/unit_cc_state_ended.{UnitCcStateEnded}
import genesis_prime/data/message/unit_tether_anchor.{UnitTetherAnchor}
import genesis_prime/data/table/id.{
  type Spell4BaseId, type Spell4Id, Spell4EffectsId,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/cast_refusal
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/mount_rental
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/spell/target_info
import genesis_prime/shared/spell/telegraph_entries.{type Opening}
import genesis_prime/shared/unit/unit_casts
import genesis_prime/unit/cast/state.{
  type Aimed, type Caster, type CreatureEffect, type Effect, type Listed,
  type Refusal, type State, type Struck, Deflected, Hit, Immune, NoClientCastId,
  NoInteractionWaits, NoItemSpell, NotSentByClient, Send, SendLogged, StateEnd,
  UnknownAnswer, UnknownCancel, UnknownRecallAction, UnknownTransportNode,
  WrongAnswerSpell,
} as cast_state
import genesis_prime/unit/combat_log_options
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// 0x07F9 for a cast of `unit_id` that failed with `result`, the bit 0 (`opcode.0x7f9`).
pub fn failed_frame(
  cast_id cast_id: Int,
  result result: cast_result.CastResult,
  unit_id unit_id: Int,
) -> Frame {
  let body =
    bit_stream.must(
      SpellFailed(cast_id:, result:, unit_id:, cut_visuals: 0),
      spell_failed.encode,
    )
  Frame(message_id: spell_failed.message_id, body:)
}

/// 0x881: the tether anchor of the unit the receiving client controls is this unit
/// (`opcode.0x881`).
pub fn tether_anchor_frame(anchor_unit_id anchor_unit_id: Int) -> Frame {
  let body =
    bit_stream.must(
      UnitTetherAnchor(anchor_unit_id:),
      unit_tether_anchor.encode,
    )
  Frame(message_id: unit_tether_anchor.message_id, body:)
}

/// 0x87f: the unit holds the crowd-control state, the effect of the go that gave it
/// `instance_id` (`opcode.0x87f`, `cc_state.instance_id`).
pub fn control_applied_frame(
  unit_id unit_id: Int,
  state state: CrowdControlState,
  instance_id instance_id: Int,
) -> Frame {
  let body =
    bit_stream.must(
      UnitCcStateApplied(unit_id:, state:, instance_id:),
      unit_cc_state_applied.encode,
    )
  Frame(message_id: unit_cc_state_applied.message_id, body:)
}

/// 0x880: the unit's crowd-control state of that cast and instance ends, its last bit
/// 0 (`opcode.0x880`, `cc_state.end`).
pub fn control_ended_frame(
  unit_id unit_id: Int,
  state state: CrowdControlState,
  cast_id cast_id: Int,
  instance_id instance_id: Int,
) -> Frame {
  let body =
    bit_stream.must(
      UnitCcStateEnded(
        unit_id:,
        state:,
        cast_id:,
        instance_id:,
        keeps_flag_4_entries: 0,
      ),
      unit_cc_state_ended.encode,
    )
  Frame(message_id: unit_cc_state_ended.message_id, body:)
}

/// The caster's combat log of the states a go landed (each entry unless the caster's combat log options hide its kind): an entry for each (0x247 of
/// type 1, removed 0), with the type 19 entry of the interrupt right after it for a state
/// that broke a cast (`strike_tell.ControlLanded.interrupted`), and a timer for each state's end entry (removed 1) at the time
/// the creature holds it until (`opcode.0x247.cc_state`). A state's end entry is never
/// written for a unit the caster's client stopped showing: `cast_proc.unit_removed` cancels it.
pub fn states_logged(
  cast cast: State,
  caster caster: Caster,
  spell4_id spell4_id: Spell4Id,
  aimed aimed: Aimed,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  list.fold(aimed.controls, #(cast, []), fn(so_far, entry) {
    let #(cast, effects) = so_far
    let #(landed, unit_id) = entry
    let state = landed.tell.row.state
    let #(cast, start) = case landed.ends_at_ms {
      lasts.EndsAtMs(ms:) -> {
        let #(cast, _, start) =
          cast_state.armed(
            cast:,
            due: StateEnd(spell4_id:, unit_id:, state:),
            after_ms: int.max(0, ms - now_ms),
          )
        #(cast, [start])
      }
      lasts.EndsUntilRemoved -> #(cast, [])
    }
    #(
      cast,
      list.flatten([
        effects,
        [
          control_logged(
            caster_unit_id: caster.unit_id,
            unit_id:,
            spell4_id:,
            state:,
            removed: False,
          ),
        ],
        case landed.interrupted {
          Some(strike_tell.Interrupted(spell4_id: interrupted)) -> [
            SendLogged(
              frame: interrupt_logged_frame(
                caster_unit_id: caster.unit_id,
                unit_id:,
                interrupting_spell4_id: spell4_id,
                interrupted_spell4_id: interrupted,
              ),
              kind: combat_log_options.interrupted,
              unit_id: caster.unit_id,
            ),
          ]
          None -> []
        },
        start,
      ]),
    )
  })
}

/// 0x247 of type 19: the caster's spell interrupted the unit's cast of
/// `interrupted_spell4_id`. The client prints '<unit> is interrupted while casting
/// <spell> by <caster>'s <interrupting spell>' from it. The cast result is
/// SpellInterrupted as the cast's 0x7f9 gives, which the client prints only for a unit that
/// interrupts itself, and the combat result is a choice, Hit, which the client shows to no
/// one (`opcode.0x247.interrupted`).
fn interrupt_logged_frame(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
  interrupting_spell4_id interrupting_spell4_id: Spell4Id,
  interrupted_spell4_id interrupted_spell4_id: Spell4Id,
) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(
        entry: combat_log_entry.Interrupted(CombatLogInterrupted(
          interrupting_spell4_id: interrupting_spell4_id.value,
          cast_result: cast_result.SpellInterrupted,
          caster_unit_id:,
          target_unit_id: unit_id,
          spell4_id: interrupted_spell4_id.value,
          combat_result: combat_result.Hit,
        )),
      ),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}

/// The effect that writes the type 1 entry of `control_logged_frame` to the caster, unless its
/// combat log options hide the kind.
pub fn control_logged(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
  spell4_id spell4_id: Spell4Id,
  state state: CrowdControlState,
  removed removed: Bool,
) -> Effect {
  SendLogged(
    frame: control_logged_frame(
      caster_unit_id:,
      unit_id:,
      spell4_id:,
      state:,
      removed:,
      armor_hit: 0,
      result: crowd_control_result.Ok,
    ),
    kind: combat_log_options.cc_state,
    unit_id: caster_unit_id,
  )
}

/// 0x247 of type 1: the state set on the unit by the caster's spell, or ended, or kept off
/// it by its Interrupt Armor, with the armor the state hit and the result. No diminishing
/// returns apply (`opcode.0x247.cc_state`).
pub fn control_logged_frame(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
  spell4_id spell4_id: Spell4Id,
  state state: CrowdControlState,
  removed removed: Bool,
  armor_hit armor_hit: Int,
  result result: crowd_control_result.CrowdControlResult,
) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(
        entry: combat_log_entry.CcState(CombatLogCcState(
          state:,
          removed: case removed {
            True -> 1
            False -> 0
          },
          interrupt_armor_hit: armor_hit,
          result:,
          diminishing_returns_id: 0,
          caster_unit_id:,
          target_unit_id: unit_id,
          spell4_id: spell4_id.value,
          combat_result: combat_result.Hit,
        )),
      ),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}

/// 0x247 of type 18: the unit took no damage from the caster's spell because it is
/// immune to it. The client shows the 'Immune' line and floater from it alone; the
/// combat result is a choice, Hit, which the client shows to no one
/// (`opcode.0x247.immunity`).
pub fn immunity_logged_frame(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
  spell4_id spell4_id: Spell4Id,
) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(
        entry: combat_log_entry.Immunity(CombatLogImmunity(
          caster_unit_id:,
          target_unit_id: unit_id,
          spell4_id: spell4_id.value,
          combat_result: combat_result.Hit,
        )),
      ),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}

/// The effect that writes the type 18 entry of `immunity_logged_frame` to the caster, unless its
/// combat log options hide the kind.
pub fn immunity_logged(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
  spell4_id spell4_id: Spell4Id,
) -> Effect {
  SendLogged(
    frame: immunity_logged_frame(caster_unit_id:, unit_id:, spell4_id:),
    kind: combat_log_options.immunity,
    unit_id: caster_unit_id,
  )
}

/// The effect that writes the type 14 entry of `armor_logged_frame` to the caster, unless its
/// combat log options hide the kind.
pub fn armor_logged(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
  spell4_id spell4_id: Spell4Id,
  amount amount: Int,
) -> Effect {
  SendLogged(
    frame: armor_logged_frame(caster_unit_id:, unit_id:, spell4_id:, amount:),
    kind: combat_log_options.modify_interrupt_armor,
    unit_id: caster_unit_id,
  )
}

/// 0x247 of type 14: the unit lost `amount` of its Interrupt Armor to the caster's
/// spell; the combat result is a choice, Hit (`opcode.0x247.modify_interrupt_armor`).
pub fn armor_logged_frame(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
  spell4_id spell4_id: Spell4Id,
  amount amount: Int,
) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(
        entry: combat_log_entry.ModifyInterruptArmor(
          CombatLogModifyInterruptArmor(
            amount:,
            caster_unit_id:,
            target_unit_id: unit_id,
            spell4_id: spell4_id.value,
            combat_result: combat_result.Hit,
          ),
        ),
      ),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}

/// 0x7ff for a cast that starts: the primary target is the unit the press named, the caster
/// for a spell cast at the caster (`Spell4TargetMechanics.targetType`), the lists are empty
/// (`spell.empty_lists`),
/// the 16-bit value is the level of the item whose use started the cast, 0 for a cast
/// that no item started (`opcode.0x7ff.caster_item_level`), and the two bits are the
/// decode's safe values (`opcode.0x7ff.own_cast`, `opcode.0x7ff.activate`). The activate
/// bit is set only for the creature's own activate cast, never for an item's cast at a
/// creature (`opcode.0x7ff.activate`: only `CastActivateSpell` sets it).
/// `place` is where the cast is: the caster's, or the point it was placed at with the
/// caster's yaw.
pub fn started_message(
  id id: Int,
  spell spell: Spell,
  root root: Spell4Id,
  parent parent: Option(Spell4Id),
  primary_target primary_target: Int,
  caster caster: Caster,
  place place: Place,
  activating activating: Bool,
  caster_item_level caster_item_level: Int,
) -> SpellStarted {
  SpellStarted(
    cast_id: id,
    spell4_id: spell.spell4_id.value,
    root_spell4_id: root.value,
    parent_spell4_id: case parent {
      Some(parent) -> parent.value
      None -> 0
    },
    caster_unit_id: caster.unit_id,
    caster_item_level:,
    primary_target_unit_id: primary_target,
    position: telegraph_entries.position_of(place:),
    yaw: cast_state.yaw_of(place:),
    initial_positions: [],
    telegraph_positions: [],
    own_cast: 1,
    creature_activate: case activating {
      True -> 1
      False -> 0
    },
  )
}

/// 0x7f4 for a go: a target info for each Hit unit in the order of the round, with
/// its target flags (`target_info.target`: `in_area` are the units the go's area chose and
/// `area_effects` the area rows of the cast's spell), each with the damage that landed, no
/// position and no missile (`opcode.0x7f4`, `spell.empty_lists`). A deflected unit has
/// no info: the 0x7fb shows it.
/// The destination is the cast's place, a placed cast's point: a guess of this project. The
/// client's ApplySpellGo (`0x14053e5a0`) keeps it with the cast; what reads it is not traced.
pub fn go_message(
  cast_id cast_id: Int,
  phase phase: Int,
  place place: Place,
  area_effects area_effects: Set(Int),
  in_area in_area: List(Int),
  struck struck: List(Struck),
  listed listed: List(#(Int, List(Listed))),
) -> SpellGo {
  let hits =
    list.filter_map(struck, fn(one) {
      case one {
        Hit(unit_id:, descriptions:, ..) -> Ok(#(unit_id, descriptions))
        Immune(unit_id:, ..) -> Ok(#(unit_id, []))
        Deflected(..) -> Error(Nil)
      }
    })
  let unstruck =
    list.filter(listed, fn(entry) {
      result.is_error(list.key_find(hits, entry.0))
    })
    |> list.map(fn(entry) { #(entry.0, []) })
  SpellGo(
    cast_id:,
    ignore_cooldown: 0,
    destination: telegraph_entries.position_of(place:),
    targets: list.append(hits, unstruck)
      |> list.index_map(fn(hit, index) {
        struck_target(
          index:,
          unit_id: hit.0,
          descriptions: hit.1,
          listed: list.key_find(listed, hit.0) |> result.unwrap([]),
          in_area: list.contains(in_area, hit.0),
          area_effects:,
        )
      }),
    initial_positions: [],
    telegraph_positions: [],
    missiles: [],
    phase:,
  )
}

/// The refusal of a press that names no ability, or no stage left of one: result 4
/// (`0x14039a040`), the same answer to a 0x9a and to a 0x4db.
pub fn refused_unknown(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
) -> Effect {
  refused(client_cast_id:, spell4_id:, result: cast_result.SpellUnknown)
}

/// The refusal of a cast as an effect that writes it: `cast_refusal.frame`.
pub fn refused(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  result result: cast_result.CastResult,
) -> Effect {
  Send(frame: cast_refusal.frame(client_cast_id:, spell4_id:, result:))
}

/// 0x0914, the charges the player holds of the ability `base`, as the client keeps them
/// (`SetAbilityCharges` 0x1405a6c90): the server writes it after each spend and each step.
pub fn charges_told(base base: Spell4BaseId, held held: Int) -> Effect {
  let body =
    bit_stream.must(
      AbilityCharges(spell4_base_id: base.value, charges: held),
      ability_charges.encode,
    )
  Send(frame: Frame(message_id: ability_charges.message_id, body:))
}

/// 0x07FD for the press's cast: the client's id, the server's, the primary target the
/// press named and the position and yaw the 0x7ff holds.
pub fn confirmed_frame(
  client_cast_id client_cast_id: Int,
  start start: SpellStarted,
) -> Frame {
  let body =
    bit_stream.must(
      SpellCastConfirmed(
        client_cast_id:,
        server_cast_id: start.cast_id,
        primary_target_unit_id: start.primary_target_unit_id,
        position: start.position,
        yaw: start.yaw,
        initial_positions: [],
        telegraph_positions: [],
      ),
      spell_cast_confirmed.encode,
    )
  Frame(message_id: spell_cast_confirmed.message_id, body:)
}

/// 0x0816 for a threshold that opens: the ability's spell as the opened spell, the bag
/// ability that was pressed as the second spell the client matches a press against (the
/// same spell unless Spell Surge swapped it), 0 for the third (the opened spell's own
/// cooldowns), and the base cast's id as the value the client sends back
/// (`opcode.0x816`).
pub fn opened_frame(
  spell4_id spell4_id: Spell4Id,
  bag_spell bag_spell: Spell4Id,
  cast_id cast_id: Int,
) -> Frame {
  let body =
    bit_stream.must(
      SpellThresholdOpened(
        spell4_id: spell4_id.value,
        resolving_spell4_id: bag_spell.value,
        cooldown_spell4_id: 0,
        cancel_cast_id: cast_id,
      ),
      spell_threshold_opened.encode,
    )
  Frame(message_id: spell_threshold_opened.message_id, body:)
}

/// 0x0817 for the index the next press casts (`opcode.0x817`).
pub fn index_frame(spell4_id spell4_id: Spell4Id, index index: Int) -> Frame {
  let body =
    bit_stream.must(
      SpellThresholdIndex(spell4_id: spell4_id.value, index:),
      spell_threshold_index.encode,
    )
  Frame(message_id: spell_threshold_index.message_id, body:)
}

/// 0x0814 for a threshold that closes, with the bit that starts the cooldowns
/// (`opcode.0x814`).
pub fn closed_frame(
  spell4_id spell4_id: Spell4Id,
  start_cooldowns start_cooldowns: Int,
) -> Frame {
  let body =
    bit_stream.must(
      SpellThresholdClosed(spell4_id: spell4_id.value, start_cooldowns:),
      spell_threshold_closed.encode,
    )
  Frame(message_id: spell_threshold_closed.message_id, body:)
}

/// 0x7ff for a cast the caller names a caster for, from where it stands: a creature's cast
/// of its attack spell on its target, or a cast a player holds for a viewer
/// (`held_start`). The target is the cast's primary target, which the client draws a client-placed
/// target row on (`0x140546e60.placement_branches`). A cast another cast starts names that
/// cast's Spell4 as its parent and the first spell of its chain as its root
/// (`opcode.0x7ff.root_parent`): `ancestors` are the spells above it, the first one first; with
/// none the spell is its own root. The
/// safe values are a player's cast's (`started_message`). The positions are the
/// `opening` of the spell's server-placed telegraph rows, which the client draws only
/// from them (`0x140546e60`, `spell.telegraph_position`), those of the caster and of the
/// target; a spell with none is sent `telegraph_entries.none`. A row the client places on
/// the caster or the target itself needs no
/// entry: it draws it from the caster's own place and facing each frame (Spell4Telegraph
/// 57886 for 85469 and 57885 for 86978, each TelegraphDamage row 16212: a rectangle 3 wide
/// and 30 long, targetTypeFlags 1, `0x14054b1b0.follows_caster`), which a 0x7ff yaw does
/// not turn.
pub fn creature_started(
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
  caster_unit_id caster_unit_id: Int,
  target_unit_id target_unit_id: Int,
  place place: Place,
  opening opening: Opening,
  ancestors ancestors: List(Spell4Id),
) -> SpellStarted {
  let #(root_spell4_id, parent_spell4_id) = case
    ancestors,
    list.last(ancestors)
  {
    [root, ..], Ok(parent) -> #(root.value, parent.value)
    [], _ | _, Error(Nil) -> #(spell4_id, 0)
  }
  SpellStarted(
    cast_id:,
    spell4_id:,
    root_spell4_id:,
    parent_spell4_id:,
    caster_unit_id:,
    caster_item_level: 0,
    primary_target_unit_id: target_unit_id,
    position: telegraph_entries.position_of(place:),
    yaw: cast_state.yaw_of(place:),
    initial_positions: opening.initial_positions,
    telegraph_positions: opening.telegraph_positions,
    own_cast: 1,
    creature_activate: 0,
  )
}

/// 0x7f4 for the go of a creature's cast with the phase `phase`, with the units its round
/// struck (none for a go that strikes no one), as a player's go is written (`go_message`), each unit's states listed with the instance ids their tells gave.
/// It passes no chosen ids, so it marks a unit by the area rows it lists there alone: a player
/// a creature's area chose and the go lists nothing on is not marked.
pub fn creature_went(
  cast_id cast_id: Int,
  phase phase: Int,
  place place: Place,
  area_effects area_effects: Set(Int),
  struck struck: List(Struck),
) -> SpellGo {
  let listed =
    list.filter_map(struck, fn(one) {
      case one {
        Hit(unit_id:, controls:, ..) | Immune(unit_id:, controls:, ..) ->
          Ok(#(
            unit_id,
            list.map(controls, fn(control) {
              cast_state.listed_by_control(tell: control.tell)
            }),
          ))
        Deflected(..) -> Error(Nil)
      }
    })
  go_message(
    cast_id:,
    phase:,
    place:,
    area_effects:,
    in_area: [],
    struck:,
    listed:,
  )
}

/// 0x7f4 for the one go, phase 0, of a creature's cast that applies effects to one unit, as the
/// unit's one target info lists them: each effect with its instance id, delay 0 and lifetime
/// (`lifetime_ms`, `opcode.0x7f4.effect_time`) and no result of its own (`SpellEffectBit`), in the
/// order given. It marks no unit as struck by an area: the guard spells that come this way
/// aim every row at the creature itself (Spell4 85474 and 85472, targetFlags 2).
pub fn creature_applied(
  cast_id cast_id: Int,
  place place: Place,
  target_unit_id target_unit_id: Int,
  effects effects: List(CreatureEffect),
) -> SpellGo {
  single_target_go(
    cast_id:,
    place:,
    ignore_cooldown: 0,
    target: target_info.target(
      index: 0,
      unit_id: target_unit_id,
      instance_count: 1,
      combat_result: combat_result.Hit,
      in_area: False,
      area_effects: set.new(),
      effects: list.map(effects, fn(effect) {
        target_info.effect(
          effect_id: effect.effect_id,
          instance_id: effect.instance_id,
          delay_ms: 0,
          lifetime_ms: effect.lifetime_ms,
          result: target_info.bit(),
        )
      }),
    ),
  )
}

/// 0x7f4 for the one go, phase 0, of a cast that applies effects to the one unit `target`
/// describes, with the place as its destination and no positions or missiles: the go of a
/// creature's cast (`creature_applied`) and of a cast a player holds for a viewer
/// (`held_start`) differ only in the target and `ignore_cooldown` (`opcode.0x7f4`).
fn single_target_go(
  cast_id cast_id: Int,
  place place: Place,
  ignore_cooldown ignore_cooldown: Int,
  target target: SpellTargetInfo,
) -> SpellGo {
  SpellGo(
    cast_id:,
    ignore_cooldown:,
    destination: telegraph_entries.position_of(place:),
    targets: [target],
    initial_positions: [],
    telegraph_positions: [],
    missiles: [],
    phase: 0,
  )
}

/// The 0x7ff and the 0x7f4 that start the cast of `view` for a viewer that was not told it by
/// its caster, from the changes the view's holder holds of it at `now_ms`: the cast is the
/// caster's, aimed at the holder, who stands at `place`, and the go lists the holder's effects
/// as a create's entry lists them (`unit_casts.targets_of`). Its item level is 0, as the
/// client's own cast built from a unit create has none (`ApplyUnitCreateCasts` 0x140458fe0), and
/// no cast of an item holds a change on another player in the client's tables.
pub fn held_start(
  view view: unit_casts.CastView,
  place place: Place,
  now_ms now_ms: Int,
) -> #(SpellStarted, SpellGo) {
  let assert [target] = unit_casts.targets_of(view:, now_ms:)
    as "a cast a player holds names the player as its one target (held_changes.cast_views)"
  #(
    creature_started(
      cast_id: view.cast_id,
      spell4_id: view.spell4_id.value,
      caster_unit_id: view.caster_unit_id,
      target_unit_id: view.primary_target,
      place:,
      opening: telegraph_entries.none,
      ancestors: [],
    ),
    single_target_go(cast_id: view.cast_id, place:, ignore_cooldown: 1, target:),
  )
}

/// 0x7fb for the units a creature's go missed, or none (`missed_message`).
pub fn creature_missed(
  cast_id cast_id: Int,
  struck struck: List(Struck),
) -> Option(SpellMissed) {
  missed_message(cast_id:, struck:)
}

/// 0x07FF for a cast that starts, which the caster's rule tells each viewer as
/// news and each viewer's connection writes the same way.
pub fn started_frame(start start: SpellStarted) -> Frame {
  let body = bit_stream.must(start, spell_started.encode)
  Frame(message_id: spell_started.message_id, body:)
}

/// 0x07F4 for a cast that goes off, written by the caster's rule and by each
/// viewer's connection the same way.
pub fn went_frame(go go: SpellGo) -> Frame {
  let body = bit_stream.must(go, spell_go.encode)
  Frame(message_id: spell_go.message_id, body:)
}

/// 0x07F8 for one tick of a periodic row of a cast on a unit, written by the caster's
/// rule and by each viewer's connection the same way (`opcode.0x7f8`).
pub fn ticked_frame(tick tick: SpellEffectTick) -> Frame {
  let body = bit_stream.must(tick, spell_effect_tick.encode)
  Frame(message_id: spell_effect_tick.message_id, body:)
}

/// 0x07F9 for a cast of `unit_id` that was interrupted: result 11 and the bit 0, written
/// by each viewer's connection before the cast's 0x7fe (`opcode.0x7f9`).
pub fn interrupted_frame(cast_id cast_id: Int, unit_id unit_id: Int) -> Frame {
  failed_frame(cast_id:, result: cast_result.SpellInterrupted, unit_id:)
}

/// 0x07FE for a cast that ends, written by the caster's rule and by each
/// viewer's connection the same way (`opcode.0x7fe`).
pub fn finished_frame(cast_id cast_id: Int) -> Frame {
  let body = bit_stream.must(SpellFinished(cast_id:), spell_finished.encode)
  Frame(message_id: spell_finished.message_id, body:)
}

/// 0x0811 for a cast taken off some units, written by the caster's rule and by each
/// viewer's connection the same way (`opcode.0x811`).
pub fn targets_removed_frame(removed removed: SpellTargetsRemoved) -> Frame {
  let body = bit_stream.must(removed, spell_targets_removed.encode)
  Frame(message_id: spell_targets_removed.message_id, body:)
}

/// 0x0813 for a cast that loses one stack on a unit, written by the caster's rule and
/// by each viewer's connection the same way (`opcode.0x813`).
pub fn stack_removed_frame(removed removed: SpellStackRemoved) -> Frame {
  let body = bit_stream.must(removed, spell_stack_removed.encode)
  Frame(message_id: spell_stack_removed.message_id, body:)
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NoClientCastId ->
      "0x009A, 0x009B, 0x0097 or 0x009D names the client's cast id 0, which its counter never gives"
    UnknownRecallAction(action:) ->
      "0x0831 holds the action "
      <> int.to_string(action)
      <> ", which is none of the 1, 2 and 3 the client sends"
    UnknownCancel(reason:, bit:) ->
      "0x0801 holds the reason "
      <> int.to_string(reason)
      <> " and the bit "
      <> int.to_string(bit)
      <> ", which the client never sends together"
    UnknownAnswer(result:) ->
      "0x0805 holds the result "
      <> int.to_string(result)
      <> ", which the client never sends"
    NoInteractionWaits(cast_id:) ->
      "0x0805 answers the cast "
      <> int.to_string(cast_id)
      <> ", which waits for no interaction's answer"
    WrongAnswerSpell(cast_id:, sent:, expected:) ->
      "0x0805 for the cast "
      <> int.to_string(cast_id)
      <> " holds the spell word "
      <> int.to_string(sent)
      <> " in place of "
      <> int.to_string(expected)
    NoItemSpell ->
      "0x0943 names an item that has no spell, which the client answers itself"
    NotSentByClient ->
      "0x0943 names a second item the client does not send for the item's spell"
    UnknownTransportNode(node_id:) ->
      "0x0141 names the taxi node "
      <> int.to_string(node_id)
      <> ", which the client's node list does not hold"
  }
}

/// One struck unit's info in a go: its place in the list, its target flags
/// (`target_info.target`), the combat result of the strike (Critical when a blow or a
/// listed heal is a critical, a server's choice for the heal), and an effect
/// info for each landed blow with its damage description and delay. The instance
/// count and the effects' instance ids number from 1 (kept by the client, no reader
/// traced), except a crowd-control state's, which is the id its tell gave
/// (genesis_prime/shared/spell/crowd_control `instance_id`). A unit whose smallest delay is 1 and
/// that holds an effect lasting until removed is told 2 for each delay of 1
/// (`target_info.told_delay_ms`).
fn struck_target(
  index index: Int,
  unit_id unit_id: Int,
  descriptions descriptions: List(hit.Description),
  listed listed: List(Listed),
  in_area in_area: Bool,
  area_effects area_effects: Set(Int),
) -> SpellTargetInfo {
  let holds_until_removed =
    list.any(listed, fn(effect) { effect.until_removed })
  let delays_ms =
    list.append(
      list.map(descriptions, fn(description) { description.delay_ms }),
      list.map(listed, fn(effect) { effect.delay_ms }),
    )
  target_info.target(
    index:,
    unit_id:,
    in_area:,
    area_effects:,
    instance_count: 1,
    combat_result: case
      list.any(descriptions, hit.is_critical)
      || list.any(listed, fn(effect) {
        case effect.damage {
          Some(description) ->
            description.combat_result == combat_result.Critical
          None -> False
        }
      })
    {
      True -> combat_result.Critical
      False -> combat_result.Hit
    },
    effects: list.append(
      list.index_map(descriptions, fn(description, effect_index) {
        target_info.effect(
          effect_id: description.spell4_effects_id,
          instance_id: effect_index + 1,
          delay_ms: target_info.told_delay_ms(
            delay_ms: description.delay_ms,
            node_delays_ms: delays_ms,
            holds_until_removed:,
          ),
          lifetime_ms: 0,
          result: spell_effect_result.Damage(SpellEffectDamage(
            description: description.damage,
          )),
        )
      }),
      list.index_map(listed, fn(effect, effect_index) {
        target_info.effect(
          effect_id: effect.effect_id.value,
          instance_id: option.unwrap(
            effect.instance_id,
            list.length(descriptions) + effect_index + 1,
          ),
          delay_ms: target_info.told_delay_ms(
            delay_ms: effect.delay_ms,
            node_delays_ms: delays_ms,
            holds_until_removed:,
          ),
          lifetime_ms: 0,
          result: case effect.damage {
            Some(description) ->
              spell_effect_result.Damage(SpellEffectDamage(description:))
            None -> target_info.bit()
          },
        )
      }),
    ),
  )
}

/// The go with each Transference row of `drains` listed with the plain result in place of
/// its damage, which the 0x247 of type 15 shows after the row's delay. The target's combat
/// result stays as the blows set it.
pub fn drains_listed_plain(
  go go: SpellGo,
  drains drains: List(spell_plan.Drain),
) -> SpellGo {
  use <- bool.guard(when: list.is_empty(drains), return: go)
  SpellGo(
    ..go,
    targets: list.map(go.targets, fn(target) {
      SpellTargetInfo(
        ..target,
        effects: list.map(target.effects, fn(effect) {
          let effect_id = Spell4EffectsId(effect.spell4_effects_id)
          case spell_plan.drain_for(drains:, effect_id:) {
            Ok(_) -> SpellEffectInfo(..effect, result: target_info.bit())
            Error(Nil) -> effect
          }
        }),
      )
    }),
  )
}

/// The go of a licence or buff of a rented mount with the life of each of its lasting effects
/// told (`opcode.0x7f4.effect_time`): the time left of the rental, which the spell's rows hold
/// (`spell_plan.lasting_for`), where 0 would let the client count the row's own.
pub fn rental_lives_told(go go: SpellGo, spell spell: Spell) -> SpellGo {
  use <- bool.guard(
    when: !list.contains(spell.groups, mount_rental.licence_group),
    return: go,
  )
  let lives =
    spell_plan.payloads(spell:, as_kind: spell_plan.as_lasting)
    |> list.filter_map(fn(held) {
      case held.row.lasts {
        lasts.For(duration_ms:) -> Ok(#(held.effect_id.value, duration_ms))
        lasts.UntilRemoved -> Error(Nil)
      }
    })
  SpellGo(
    ..go,
    targets: list.map(go.targets, fn(target) {
      let effects =
        list.map(target.effects, fn(effect) {
          case list.key_find(lives, effect.spell4_effects_id) {
            Ok(lifetime_ms) -> SpellEffectInfo(..effect, lifetime_ms:)
            Error(Nil) -> effect
          }
        })
      SpellTargetInfo(..target, effects:)
    }),
  )
}

/// The health a blow took: its health damage without the overkill, which is the number the
/// client's damage line reads (`0x140563dc0`).
pub fn health_dealt(damage damage: SpellDamageDescription) -> Int {
  int.max(damage.health_damage_with_overkill - damage.overkill, 0)
}

/// The type 15 entry of a drain's blow: the damage as the client's damage line reads it, the
/// heals it paid and the cast data.
pub fn transference_log(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
  spell4_id spell4_id: Spell4Id,
  damage damage: SpellDamageDescription,
  heals heals: List(TransferenceHeal),
) -> CombatLogTransference {
  CombatLogTransference(
    damage_amount: health_dealt(damage:),
    damage_type: damage.damage_type,
    shield: damage.shield_absorbed,
    absorption: damage.absorbed,
    overkill: damage.overkill,
    glance_amount: damage.glance,
    target_vulnerable: 0,
    heals:,
    caster_unit_id:,
    target_unit_id: unit_id,
    spell4_id: spell4_id.value,
    combat_result: damage.combat_result,
  )
}

/// 0x247 of type 15 (`opcode.0x247.transference`).
pub fn transference_logged_frame(log log: CombatLogTransference) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(entry: combat_log_entry.Transference(log)),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}

/// The effect that writes the type 15 entry to the caster, unless its combat log options hide
/// the kind.
pub fn transference_logged(log log: CombatLogTransference) -> Effect {
  SendLogged(
    frame: transference_logged_frame(log:),
    kind: combat_log_options.transference,
    unit_id: log.caster_unit_id,
  )
}

/// 0x7fb for the deflected units of a go, or none when none was deflected: each
/// entry has reason 0 (Dodge, which the client shows as Deflect) and time 0
/// (`opcode.0x7fb`, `opcode.0x7fb.time`).
pub fn missed_message(
  cast_id cast_id: Int,
  struck struck: List(Struck),
) -> Option(SpellMissed) {
  case
    list.filter_map(struck, fn(one) {
      case one {
        Deflected(unit_id:) ->
          Ok(SpellMiss(unit_id:, reason: miss_reason.Dodge, time_ms: 0))
        _ -> Error(Nil)
      }
    })
  {
    [] -> None
    misses -> Some(SpellMissed(cast_id:, misses:))
  }
}

/// 0x07FB for a cast whose targets were missed, written by the caster's rule and by
/// each viewer's connection the same way.
pub fn missed_frame(missed missed: SpellMissed) -> Frame {
  let body = bit_stream.must(missed, spell_missed.encode)
  Frame(message_id: spell_missed.message_id, body:)
}
