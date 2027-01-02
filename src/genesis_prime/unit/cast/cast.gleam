//// A player's casts, a feature of the game connection's rule
//// (genesis_prime/connection/connection) as movement and chat are: the press of an
//// ability on the action bar, the answers the client expects, the cast bar and
//// cooldowns it keeps, the cast's go and finish, the child casts a Proxy effect
//// starts, the thresholds of a RapidTap or ChargeRelease ability, and the cast's
//// end when the client cancels it. The caster's connection owns its casts, sends
//// every message about them; viewers' connections write the same news for a cast they know.
////
//// ```
//// client         connection (this rule)                         viewers' connections
//// 0x9a press ──▶ bag index ─▶ the ability's tree (genesis_prime/shared/spell/spell_plan)
////                an open threshold of the ability ─▶ the stage its index names
////                a refusal of the client's own checks ──▶ 0x7fc {client id, Spell4 id, result}
////                the spell's cast conditions last (CasterCast 151, TargetCast 281)
////                accepted: id k = mint(unit, n); the gcd starts
//// ◀── 0x7fd {client id, k, caster}                  (the caster's cast starts in its client)
////                Broadcast(CastStarted) ─▶ the map ─▶ 0x7ff, when its client shows the caster
//// ◀── 0x816 {ability, ability, 0, k}   a RapidTap or ChargeRelease press opens its threshold
//// ◀── 0x817 {ability, index}           the next tap's stage, or the next charge level (a timer)
////                cast time 0: the go at once; else StartTimer(go)
//// ◀── 0x7f4 {k, phase 0, no target}  ◀── Broadcast(CastWent) ─▶ 0x7f4, for a cast it wrote
////                the spell's own cooldown and its groups start at the go its method names
////                each Proxy of the phase: StartTimer(delay), or at once for delay 0
////                a child: id k2 = mint, root = the pressed spell, parent = the proxying spell
//// ◀── 0x7ff {k2, ..}        Broadcast(CastStarted) ───▶ 0x7ff
//// ◀── 0x7f4, 0x7fe          its go and finish, as the pressed cast's
//// ◀── 0x7fe {k}             Broadcast(CastFinished) ──────▶ 0x7fe, for a cast it wrote
//// ◀── 0x814 {ability, bit}  the last tap or the release closes the threshold
//// 0x801 {k, 6, 1} ─────────▶ the cast ends: its timers cancelled, 0x7fe to all
//// each input in the world ─▶ `persisted`: a lasting cast whose persistence stopped holding
////                ends ─▶ 0x7f9 {k, 282 or 283}, then 0x7fe {k}; Broadcast(CastFinished)
//// each input ─▶ `settled`: the stealth change (0x8f5), then held procs cast ─▶ 0x7ff, no 0x7fd
//// 0x4db held 1 ─▶ the same press again while held (StartTimer(repeat))
//// 0x4db held 0 ─▶ the repeat ends; a charge fires its stage
//// ```
////
//// - The go is 0x7f4, no target; the phase its index or the pulse's (`opcode.0x7f4.phase`).
//// - A child's root is the pressed spell, its parent the Proxy's (`opcode.0x7ff.root_parent`).
//// - The cancel is 0x801: the cast ends, its timers cancelled, 0x7fe to all (`opcode.0x801`).
//// - A cast's news goes to the map once as `Broadcast`; a viewer writes a cast it knows.

import genesis_prime/data/gap
import genesis_prime/data/message/ability_hold
import genesis_prime/data/message/cancel_buff.{type CancelBuff}
import genesis_prime/data/message/cancel_cast.{type CancelCast, CancelCast}
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_ability_at_point
import genesis_prime/data/message/cast_activate
import genesis_prime/data/message/cast_bar_shortcut
import genesis_prime/data/message/cast_bind_point
import genesis_prime/data/message/cast_objective_ability
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_activate_unit
import genesis_prime/data/message/client_side_interaction_result
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/float32
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/item_use as item_use_message
import genesis_prime/data/message/rapid_transport_request.{
  type RapidTransportRequest,
}
import genesis_prime/data/message/recall_action
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/stuck_recall
import genesis_prime/data/message/tradeskill_circuit_finish
import genesis_prime/data/message/tradeskill_craft
import genesis_prime/data/message/tradeskill_grid_finish
import genesis_prime/data/table/bind_point.{type BindPoint}
import genesis_prime/data/table/id.{
  type Item2Id, type Spell4BaseId, type Spell4EffectsId, type Spell4Id, Spell4Id,
}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{
  type Now, type TimerId, LogDebug, LogInfo, LogWarning,
}
import genesis_prime/platform/store/item_gives.{type ItemGives}
import genesis_prime/shared/combat/ability_charges.{type Charges}
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/cooldown
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/quest/objective_advance
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/class_resource.{type Payment}
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan.{type Plans, type Proxy, type Spell}
import genesis_prime/shared/spell/summon
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/unit/bind_faction
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/control as cast_control
import genesis_prime/unit/cast/cost as cast_cost
import genesis_prime/unit/cast/drain
import genesis_prime/unit/cast/field as cast_field
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/gate as cast_gate
import genesis_prime/unit/cast/heal as cast_heal
import genesis_prime/unit/cast/persist as cast_persist
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/press_target
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{
  type Activating, type ActivationStart, type AdvanceWith, type Aimed,
  type AimedPress, type Applied, type Caster, type Effect, type Fact,
  type FieldAsked, type HeldProc, type Holder, type Interaction,
  type ItemAtPlace, type ItemPress, type Lingering, type Listed, type Live,
  type Paid, type PressOrigin, type PressRefusal, type PressTarget,
  type PressedFrom, type ProcHold, type ProxyTickAsked, type Reached,
  type Refusal, type Resolution, type Restricting, type Role, type Standing,
  type StandingKey, type State, type Struck, type TargetVerdict, type TickAsked,
  type Used, type UsedUnit, Accept, Activated, Activating, Activation,
  ActivationStart, Aimed, AimedPress, AnswerSucceeded, Applied, AutoAttack,
  AwaitingAnswer, Base, Bound, Broadcast, CannotTell, CastClears,
  CasterChangeEnds, CasterChangeStarts, ChargeLevel, ChargeStep, Child,
  ClientCast, Completed, CooldownEnds, CooldownKept, CooldownModifierEnds,
  CooldownModifierStarts, Craft, Deflected, Described, DrainDue, Escape, Field,
  FieldAsked, FieldLook, FindFieldUnits, Finish, FinishTold, ForcedMoveStart,
  Frames, GateFails, Go, GoAsked, GoTo, GridFinish, Healing, Held, HeldKey,
  HeldProc, Hit, HitCaster, HitOtherPlayer, Hold, HoldForCast, Holding, Immune,
  Item, ItemAtPlace, ItemPress, Lingering, Listed, Live, Log, ModifierEnd,
  ModifierStart, NoClientCastId, NoInteraction, NoInteractionWaits, NoItemSpell,
  NodesEnd, NotBuilt, NotSentByClient, OnCaster, OnNamedCreature, OnPlayer,
  Passive, Plain, PlayerChangeEnd, PressNotBuilt, PressRefused, PressedAt,
  ProcDue, QuestAdvanceDue, QuestAdvanced, QuestButton, RapidTransport, Reached,
  Recall, Refuse, RepeatHeld, Resolution, ResourceMoved, RestrictionEnd,
  RideBoarded, RideLeft, Send, Shortcut, ShortcutCast, Stage, Standing,
  StandingKey, StartChild, StartHeld, Started, StartedMoving, Starts, State,
  StateEnd, StealthChanged, Strike, SummonGone, SummonMade, TargetModifierStart,
  Threshold, Tick, UnbuiltItemSpell, UnbuiltShortcut, UnbuiltSpell,
  UnbuiltStandingSpell, UnknownAnswer, UnknownCancel, UnknownRecallAction,
  UnknownTransportNode, UnreadItemPrerequisite, UnreadLinkPrerequisite,
  UnreadPrerequisite, UnreadShortcutPick, UsedUnit, UsedUnitDespawns, WindowEnd,
  WithCast, WithNothing, WithUse, WrongAnswerSpell,
} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/cast/tool_press
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/sight/player_state
import genesis_prime/unit/spell/class_attack
import genesis_prime/unit/spell/item_use
import genesis_prime/unit/spell/proc
import genesis_prime/unit/spell/shortcut_spell
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}

/// How long a held key's first press waits for a moving caster to stand, from the first such
/// refusal. This server's choice: above the client's movement send interval, 125 ms
/// (opcode.0x637), and above the longest time the client's recordings took from a held press
/// to the move that says it stands, 151 ms.
const standing_wait_ms = 200

/// How often the waiting press is asked again.
const standing_ask_ms = 50

/// The caster's 0x9a, 0x4DB, 0x801 or 0x805, decided: the new state and what
/// the connection must do, or the refusal that ends the connection. `now` is the
/// time of the input; the plans give each ability's tree, and `target_of` says what the
/// unit a press names is to the caster's connection (its picture), which the spell's
/// targeting kind judges (genesis_prime/unit/cast/press `at_a_unit`).
pub fn take(
  cast cast: State,
  asked asked: intent_unit.Cast,
  caster caster: Caster,
  plans plans: Plans,
  target_of target_of: fn(Int) -> activate.Target,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  case asked {
    intent_unit.Pressed(press:) ->
      pressed(cast:, press:, caster:, plans:, target_of:, now:)
    intent_unit.PressedAtPoint(press:) ->
      pressed_at_point(cast:, press:, caster:, plans:, now:)
    intent_unit.KeyHeld(hold:) ->
      key_held(cast:, change: hold, caster:, plans:, target_of:, now:)
    intent_unit.DefaultAttack(attack: _) ->
      Ok(default_attack(cast:, caster:, plans:, target_of:, now_ms:))
    intent_unit.Cancelled(cancel:) ->
      cancelled(cast:, cancel:, caster:, now:)
      |> result.map(fn(taken) { released(taken:, caster:, now_ms:) })
    intent_unit.BuffCancelled(cancel:) ->
      buff_cancelled(cast:, cancel:, caster:, now_ms:)
      |> result.map(fn(taken) { released(taken:, caster:, now_ms:) })
    intent_unit.Answered(answer:) ->
      answered(cast:, answer:, caster:, now_ms:)
      |> result.map(fn(taken) { released(taken:, caster:, now_ms:) })
  }
  |> result.map(fn(taken) { continued(taken:, caster:, now_ms:) })
  |> result.map(fn(taken) {
    settled(cast:, fired: False, own: [], step: fn() { taken })
  })
}

/// The caster's 0x97, the right-click of a unit, decided: the client's cast
/// of the unit's activate spell (`opcode.0x97`). `target_of` says what the unit the
/// message names is to the caster's connection (its picture), and `caster_radius` is the
/// hit radius of the caster's own body, which the range check takes beside the target's.
/// The spell is the creature's pick (genesis_prime/shared/spell/activate `pick`); a cast that
/// cannot start is refused with the result the client names, and one that can runs as any
/// cast does, for the activate cast time (`cast_press.activation_spell`), and its last go raises `Activated`.
pub fn activate(
  cast cast: State,
  press press: cast_activate.CastActivate,
  caster caster: Caster,
  activations activations: activate.Activations,
  target_of target_of: fn(Int) -> activate.Target,
  caster_radius caster_radius: Float,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  activation_pressed(
    cast:,
    press:,
    caster:,
    activations:,
    target_of:,
    caster_radius:,
    now_ms:,
  )
  |> press_settled(cast:, caster:, now_ms:)
}

/// What a press the rule decided came to once the held ability is cast again when it left
/// nothing in its way (`continued`) and the input's events are settled (`settled`).
fn press_settled(
  decided decided: Result(#(State, List(Effect)), Refusal),
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Refusal) {
  decided
  |> result.map(fn(taken) { continued(taken:, caster:, now_ms:) })
  |> result.map(fn(taken) {
    settled(cast:, fired: False, own: [], step: fn() { taken })
  })
}

/// The caster's 0x98, the right-click of a Transmat Terminal, decided: the client's cast of
/// the bind spell (`opcode.0x98`, `spell4.8566`), which runs as an activate cast does: it
/// waits for the client's yes (`opcode.0x805`), and its last go raises `Bound` with the
/// BindPoint id of the terminal's creature beside the `Activated` of the unit. `target_of` and
/// `caster_radius` are as `activate`'s. A press the client would not have sent (a unit with no
/// bind point, one of another faction, a repeat of an id the state took) is refused or dropped
/// as an activate press is, with one log line, and one that is out of the spell's range is
/// refused with the range's result. The held bind point is the character's to judge: the
/// client never offers it (`interaction.kind_4.offer`).
pub fn bind(
  cast cast: State,
  press press: cast_bind_point.CastBindPoint,
  caster caster: Caster,
  activations activations: activate.Activations,
  target_of target_of: fn(Int) -> activate.Target,
  caster_radius caster_radius: Float,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  bind_pressed(
    cast:,
    press:,
    caster:,
    activations:,
    target_of:,
    caster_radius:,
    now_ms:,
  )
  |> press_settled(cast:, caster:, now_ms:)
}

/// The caster's 0x831, a press of one of the Stuck window's recall buttons, decided: the
/// client's cast of the action's recall spell on the caster (`opcode.0x831`), which runs its
/// time out (`activate.recall_spell`), and whose last go raises `Completed` with the recall.
/// The prerequisite, the cooldown group and a running cast refuse it as any press of the
/// caster's own spell is refused. The house recall runs as the bind does, its end telling the
/// character, which takes a residence owner to their instance of the Skyplot (the plan holds no
/// effect for the HousingTeleport, Spell4Effects type 22). The death recall is refused as not
/// built, and an action the client never sends (`Other`) ends the connection. A dead caster is not refused
/// here: the three spells name Spell4Conditions 19, which has no bit for the caster's death,
/// so the bind recall's refusal of the dead waits for the character, at the cast's go.
pub fn recall(
  cast cast: State,
  press press: stuck_recall.StuckRecall,
  caster caster: Caster,
  activations activations: activate.Activations,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  recall_pressed(cast:, press:, caster:, activations:, now_ms:)
  |> press_settled(cast:, caster:, now_ms:)
}

/// The caster's 0x852, a press of Craft at a station for a plain recipe, decided: the client's
/// cast of the craft spell (`craft_spell`), which runs its time out and whose last go raises
/// `Completed` with the station, the recipe and the count (`opcode.0x852`). The prerequisite, the
/// cooldown group and a running cast refuse it as any press of the caster's own spell is
/// refused; a recipe that is no plain one, sent with no cast, goes to the character at once as
/// `Completed`, which starts a circuit craft or refuses it; a recipe the server does not build (`craft_spell.Verdict`) is refused as an unbuilt
/// cast and tells the client the result 0x853 with pass 0, as does every craft that ends before
/// its last go.
pub fn craft(
  cast cast: State,
  press press: tradeskill_craft.TradeskillCraft,
  caster caster: Caster,
  activations activations: activate.Activations,
  verdict verdict: craft_spell.Verdict,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  let schematic_id = press.schematic_id
  // A recipe that is no plain one, sent with no cast, goes to the character at once, which
  // starts a circuit craft or refuses it.
  use <- bool.lazy_guard(
    when: press.client_cast_id == 0
      && case verdict {
      craft_spell.NotPlain(..) -> True
      craft_spell.Buildable | craft_spell.NotBuilt(..) -> False
    },
    return: fn() {
      Ok(
        #(cast, [
          Completed(from: Craft(
            station_unit_id: press.station_unit_id,
            schematic_id:,
            count: press.count,
          )),
        ]),
      )
    },
  )
  craft_pressed(
    cast:,
    press: CraftPress(
      client_cast_id: press.client_cast_id,
      schematic_id:,
      from: Craft(
        station_unit_id: press.station_unit_id,
        schematic_id:,
        count: press.count,
      ),
      began: [],
      failed: list.map(craft_spell.failed_frames(schematic_id:), fn(frame) {
        Send(frame:)
      }),
    ),
    caster:,
    activations:,
    verdict:,
    now_ms:,
  )
  |> press_settled(cast:, caster:, now_ms:)
}

/// The caster's 0x850, a press of Finish on a grid craft, decided: the client's cast of the
/// same craft spell. The character holds the craft, so it is told that the cast began
/// (`FinishTold`), that its last go came (`Completed`) or that it ended before it. A press that
/// is refused, and a cast that ends early, tell the client no 0x853: that clears the craft it
/// holds (`0x1405e6690`), which stays (`opcode.0x850`).
pub fn grid_finish(
  cast cast: State,
  press press: tradeskill_grid_finish.TradeskillGridFinish,
  caster caster: Caster,
  activations activations: activate.Activations,
  verdict verdict: craft_spell.Verdict,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  finish_pressed(
    cast:,
    client_cast_id: press.client_cast_id,
    station_unit_id: press.station_unit_id,
    schematic_id: press.schematic_id,
    event: craft_spell.Began(tradeskill_schematic2_id: press.schematic_id),
    caster:,
    activations:,
    verdict:,
    now:,
  )
}

/// The client's 0x84f, the finish of a circuit craft: the same cast as a grid finish's, whose
/// start tells the character all the client says of the finish.
pub fn circuit_finish(
  cast cast: State,
  press press: tradeskill_circuit_finish.TradeskillCircuitFinish,
  caster caster: Caster,
  activations activations: activate.Activations,
  verdict verdict: craft_spell.Verdict,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  finish_pressed(
    cast:,
    client_cast_id: press.client_cast_id,
    station_unit_id: press.station_unit_id,
    schematic_id: press.schematic_id,
    event: craft_spell.BeganCircuit(press:),
    caster:,
    activations:,
    verdict:,
    now:,
  )
}

/// The cast a finish of a held craft runs, which tells the character `event` when it begins and
/// its station when it lands.
fn finish_pressed(
  cast cast: State,
  client_cast_id client_cast_id: Int,
  station_unit_id station_unit_id: Int,
  schematic_id schematic_id: Int,
  event event: craft_spell.FinishEvent,
  caster caster: Caster,
  activations activations: activate.Activations,
  verdict verdict: craft_spell.Verdict,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  craft_pressed(
    cast:,
    press: CraftPress(
      client_cast_id:,
      schematic_id:,
      from: GridFinish(client_cast_id:, station_unit_id:),
      began: [
        FinishTold(cast: craft_spell.FinishCast(client_cast_id:, event:)),
      ],
      failed: [],
    ),
    caster:,
    activations:,
    verdict:,
    now_ms:,
  )
  |> press_settled(cast:, caster:, now_ms:)
}

/// One press of the craft spell: a plain craft's or a finish's.
type CraftPress {
  CraftPress(
    client_cast_id: Int,
    schematic_id: Int,
    from: cast_state.PressedFrom,
    /// What a cast that begins tells besides its frames.
    began: List(Effect),
    /// What a refused press tells besides the cast's refusal.
    failed: List(Effect),
  )
}

/// The caster's 0x141, a press of a rapid transport to a taxi node, decided from the server's
/// `verdict` on the node (`rapid_transport.decide`): the client's cast of the transport spell
/// (GameFormula 1307's dataint0), whose last go raises `Completed` with the ride (`opcode.0x141`).
/// A node the tables do not hold is bytes the client never makes and ends the connection; a node
/// the client's checks refuse is told 0x07FC with result 330 (`RapidTransport_Invalid`); a press
/// while the transport's own cooldown runs is the client's token spell, which is refused as an
/// unbuilt cast. A running cast, a cooldown group or a prerequisite refuse the press as any press
/// of the caster's own spell is refused.
pub fn rapid_transport(
  cast cast: State,
  press press: RapidTransportRequest,
  verdict verdict: Result(rapid_transport.Ride, rapid_transport.Refusal),
  caster caster: Caster,
  activations activations: activate.Activations,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  rapid_transport_pressed(
    cast:,
    press:,
    verdict:,
    caster:,
    activations:,
    now_ms:,
  )
  |> press_settled(cast:, caster:, now_ms:)
}

fn rapid_transport_pressed(
  cast cast: State,
  press press: RapidTransportRequest,
  verdict verdict: Result(rapid_transport.Ride, rapid_transport.Refusal),
  caster caster: Caster,
  activations activations: activate.Activations,
  now_ms now_ms: Int,
) -> Answer {
  let client_cast_id = press.client_cast_id
  let spells = activations.transport
  use <- bool.guard(when: client_cast_id == 0, return: Error(NoClientCastId))
  use <- bool.guard(
    when: cast_state.press_refused(cast:, client_cast_id:),
    return: repeat_dropped(cast:, what: "rapid transport cast", client_cast_id:),
  )
  case verdict {
    Error(rapid_transport.UnknownNode) ->
      Error(UnknownTransportNode(node_id: press.taxi_node_id))
    Error(rapid_transport.TooNear)
    | Error(rapid_transport.NotOpen)
    | Error(rapid_transport.InCombat) ->
      Ok(
        #(cast, [
          cast_frame.refused(
            client_cast_id:,
            spell4_id: spells.plain,
            result: cast_result.RapidTransportInvalid,
          ),
        ]),
      )
    Ok(ride) ->
      case
        cooldown.left_ms(
          book: cast.cooldowns,
          spell4_id: Spell4Id(spells.plain),
          now_ms:,
        )
      {
        0 ->
          rapid_transport_begun(
            cast:,
            caster:,
            activations:,
            client_cast_id:,
            now_ms:,
            ride:,
          )
        _ ->
          cast_press.not_built_refusal(
            cast:,
            client_cast_id:,
            spell4_id: spells.token,
            key: UnbuiltSpell(spell4_id: spells.token),
            result: cast_result.IllegalSpellCast,
            why: "the transport spell is on its cooldown, which the client answers with the token spell, whose fare is not built",
          )
      }
  }
}

/// The transport cast of a press that passed the node's checks, with the press's client cast id
/// taken so a repeat of it starts nothing.
fn rapid_transport_begun(
  cast cast: State,
  caster caster: Caster,
  activations activations: activate.Activations,
  client_cast_id client_cast_id: Int,
  now_ms now_ms: Int,
  ride ride: rapid_transport.Ride,
) -> Answer {
  case
    activation_plan(
      cast:,
      client_cast_id:,
      activations:,
      spell4_id: activations.transport.plain,
    )
  {
    Error(answer) -> answer
    Ok(#(spell, _effects, _despawns, _dropped, _limits)) ->
      accepted_press(
        cast:,
        caster:,
        now_ms:,
        client_cast_id:,
        spell: cast_press.shortcut_spell_of(spell:),
        primary_target: caster.unit_id,
        role: Shortcut(
          interaction: cast_press.interaction_of(spell:),
          aimed: None,
          from: RapidTransport(
            ride:,
            client_cast_id:,
            spell4_id: activations.transport.plain,
          ),
        ),
        target_subject: None,
        dropping: fn(cast) { #(cast, []) },
      )
      |> result.map(fn(pressed) {
        case pressed {
          CastBegan(taken: #(after, effects)) -> #(
            cast_state.press_recorded(cast: after, client_cast_id:),
            effects,
          )
          PressAnswered(taken:) -> taken
        }
      })
  }
}

fn craft_pressed(
  cast cast: State,
  press press: CraftPress,
  caster caster: Caster,
  activations activations: activate.Activations,
  verdict verdict: craft_spell.Verdict,
  now_ms now_ms: Int,
) -> Answer {
  let CraftPress(client_cast_id:, schematic_id:, from:, began:, failed:) = press
  let spell4_id = activations.craft_spell
  // Cast id 0 names no cast: nothing is made.
  use <- bool.guard(
    when: client_cast_id == 0,
    return: Ok(
      #(cast, [
        Log(
          level: LogWarning,
          text: "the craft of schematic "
            <> int.to_string(schematic_id)
            <> " has no client cast id and makes nothing",
        ),
      ]),
    ),
  )
  use <- bool.guard(
    when: cast_state.press_refused(cast:, client_cast_id:),
    return: repeat_dropped(cast:, what: "craft cast", client_cast_id:),
  )
  case verdict {
    craft_spell.NotBuilt(why:) | craft_spell.NotPlain(why:) ->
      cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id:,
        key: UnbuiltSpell(spell4_id:),
        result: cast_result.IllegalSpellCast,
        why:,
      )
      |> result.map(fn(refused) { #(refused.0, list.append(refused.1, failed)) })
    craft_spell.Buildable ->
      case activation_plan(cast:, client_cast_id:, activations:, spell4_id:) {
        Error(answer) ->
          result.map(answer, fn(refused) {
            #(refused.0, list.append(refused.1, failed))
          })
        Ok(#(spell, _effects, _despawns, _dropped, _limits)) ->
          accepted_press(
            cast:,
            caster:,
            now_ms:,
            client_cast_id:,
            spell: cast_press.shortcut_spell_of(spell:),
            primary_target: caster.unit_id,
            role: Shortcut(
              interaction: cast_press.interaction_of(spell:),
              aimed: None,
              from:,
            ),
            target_subject: None,
            dropping: fn(cast) { #(cast, []) },
          )
          |> result.map(fn(pressed) {
            case pressed {
              CastBegan(taken: #(after, effects)) -> #(
                cast_state.press_recorded(cast: after, client_cast_id:),
                list.append(effects, began),
              )
              // A guess: a press the live cast refuses (a second one while a craft runs, say) is
              // told 0x853 pass 0 as every refused craft is. The client keeps one pending craft,
              // which each press sets and only a 0x853 clears (`opcode.0x853`); the stock Lua
              // sends no second press, so only a changed client meets this.
              PressAnswered(taken: #(answered, effects)) -> #(
                answered,
                list.append(effects, failed),
              )
            }
          })
      }
  }
}

/// What a press answered, a refusal's frame or a dropped repeat, or the connection's end.
type Answer =
  Result(#(State, List(Effect)), Refusal)

/// The answer to a press whose client cast id is not above the highest the state took: a
/// repeat, which starts nothing and is logged once as a warning.
fn repeat_dropped(
  cast cast: State,
  what what: String,
  client_cast_id client_cast_id: Int,
) -> Answer {
  Ok(
    #(cast, [
      Log(
        level: LogWarning,
        text: "the "
          <> what
          <> " has the client cast id "
          <> int.to_string(client_cast_id)
          <> ", not above the highest the state took: a repeat, which starts nothing",
      ),
    ]),
  )
}

fn bind_pressed(
  cast cast: State,
  press press: cast_bind_point.CastBindPoint,
  caster caster: Caster,
  activations activations: activate.Activations,
  target_of target_of: fn(Int) -> activate.Target,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
) -> Answer {
  use <- bool.guard(
    when: press.client_cast_id == 0,
    return: Error(NoClientCastId),
  )
  let client_cast_id = press.client_cast_id
  let unit_id = press.target_unit_id
  use <- bool.guard(
    when: cast_state.press_refused(cast:, client_cast_id:),
    return: repeat_dropped(
      cast:,
      what: "bind cast of unit " <> int.to_string(unit_id),
      client_cast_id:,
    ),
  )
  let decided = {
    use
      Pressable(
        creature_id:,
        spawn_id:,
        creature:,
        checklist_index:,
        body:,
        alive:,
        held:,
      )
    <- result.try(pressable(
      cast:,
      client_cast_id:,
      unit_id:,
      kind: "bind",
      target: target_of(unit_id),
    ))
    use point <- result.try(bind_point_offered(
      cast:,
      caster:,
      activations:,
      client_cast_id:,
      unit_id:,
      creature_id:,
    ))
    use #(spell, effects, despawns, dropped, limits) <- result.try(
      activation_plan(
        cast:,
        client_cast_id:,
        activations:,
        spell4_id: activations.bind_spell,
      ),
    )
    Ok(
      activation_decided(
        cast:,
        caster:,
        caster_radius:,
        now_ms:,
        client_cast_id:,
        unit_id:,
        creature_id:,
        spawn_id:,
        checklist_index:,
        creature:,
        target: body,
        alive:,
        held:,
        by_item: False,
        spell:,
        cast_time_ms: activate.cast_time_for(
          creature:,
          spell4_id: spell.spell4_id.value,
        ),
        effects:,
        despawns:,
        dropped:,
        limits:,
      )
      |> result.map(fn(checked) {
        case checked {
          ActivationAnswered(taken:) -> taken
          ActivationPassed(start:) ->
            bind_begun(cast:, now_ms:, start:, bind_point_id: point.id)
        }
      }),
    )
  }
  case decided {
    Ok(answer) -> answer
    Error(answer) -> answer
  }
}

fn recall_pressed(
  cast cast: State,
  press press: stuck_recall.StuckRecall,
  caster caster: Caster,
  activations activations: activate.Activations,
  now_ms now_ms: Int,
) -> Answer {
  use spell4_id <- result.try(
    activate.recall_spell(activations:, action: press.action)
    |> result.replace_error(
      UnknownRecallAction(action: recall_action.to_value(press.action)),
    ),
  )
  use <- bool.guard(
    when: press.client_cast_id == 0,
    return: Error(NoClientCastId),
  )
  let client_cast_id = press.client_cast_id
  use <- bool.guard(
    when: cast_state.press_refused(cast:, client_cast_id:),
    return: repeat_dropped(cast:, what: "recall cast", client_cast_id:),
  )
  use <- recall_built(cast:, action: press.action, client_cast_id:, spell4_id:)
  case activation_plan(cast:, client_cast_id:, activations:, spell4_id:) {
    Error(answer) -> answer
    Ok(#(spell, _effects, _despawns, _dropped, _limits)) ->
      accepted_press(
        cast:,
        caster:,
        now_ms:,
        client_cast_id:,
        spell: cast_press.shortcut_spell_of(spell:),
        primary_target: caster.unit_id,
        role: Shortcut(
          interaction: cast_press.interaction_of(spell:),
          aimed: None,
          from: Recall(action: press.action),
        ),
        target_subject: None,
        dropping: fn(cast) { #(cast, []) },
      )
      |> result.map(fn(pressed) {
        case pressed {
          CastBegan(taken: #(after, effects)) -> #(
            cast_state.press_recorded(cast: after, client_cast_id:),
            effects,
          )
          PressAnswered(taken:) -> taken
        }
      })
  }
}

/// Runs `built` for the recalls the server builds: the bind recall's Teleport, and the house
/// recall, whose HousingTeleport (Spell4Effects type 22, Spell4 49882) the character carries out
/// at the cast's last go. The death recall's SupportStuck (type 130, Spell4 52577) is not built,
/// so its press is refused as an unbuilt cast: a cast bar and the spell's cooldown groups would
/// be the only thing the player got.
fn recall_built(
  cast cast: State,
  action action: recall_action.RecallAction,
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  built built: fn() -> Answer,
) -> Answer {
  let refused = fn(why) {
    cast_press.not_built_refusal(
      cast:,
      client_cast_id:,
      spell4_id:,
      key: UnbuiltSpell(spell4_id:),
      result: cast_result.IllegalSpellCast,
      why:,
    )
  }
  case action {
    recall_action.RecallBind
    | recall_action.RecallHouse
    | recall_action.Other(_) -> built()
    recall_action.RecallDeath ->
      refused(
        "the death recall is not built: its effect is SupportStuck, Spell4Effects type 130",
      )
  }
}

/// The BindPoint row of the creature the press names, or the answer that refuses a press the
/// client would not have sent: a creature with no bind point, or one of another faction.
fn bind_point_offered(
  cast cast: State,
  caster caster: Caster,
  activations activations: activate.Activations,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  creature_id creature_id: Int,
) -> Result(BindPoint, Answer) {
  let not_offered = fn(why) {
    Error(not_offered(cast:, client_cast_id:, unit_id:, kind: "bind", why:))
  }
  case dict.get(activations.bind_points, creature_id) {
    Error(Nil) -> not_offered("names a creature with no bind point")
    Ok(point) ->
      case bind_faction.fits(row: point, faction_id: caster.factions.current) {
        False -> not_offered("names a bind point of another faction")
        True -> Ok(point)
      }
  }
}

/// The bind cast a press that passed its checks starts (`activation_decided`): the activate
/// cast of the terminal, whose last go binds `bind_point_id`, with the press's client cast id
/// taken so a repeat of it starts nothing.
fn bind_begun(
  cast cast: State,
  now_ms now_ms: Int,
  start start: ActivationStart,
  bind_point_id bind_point_id: Int,
) -> #(State, List(Effect)) {
  let role = case start.role {
    Activation(activating:, interaction:) ->
      Activation(
        activating: Activating(..activating, bind_point_id: Some(bind_point_id)),
        interaction:,
      )
    Child(..) | Base(..) | Stage(..) | Passive(..) | Shortcut(..) -> start.role
  }
  let #(after, effects) =
    activation_begun(cast:, now_ms:, start: ActivationStart(..start, role:))
  #(
    cast_state.press_recorded(cast: after, client_cast_id: start.client_cast_id),
    effects,
  )
}

/// The plan of the activate spell `spell4_id`: its spell, Activate rows, dropped rows and
/// limits, or the answer that refuses a press for it, as the spell the table holds no row for
/// or the plans cannot carry gets.
fn activation_plan(
  cast cast: State,
  client_cast_id client_cast_id: Int,
  activations activations: activate.Activations,
  spell4_id spell4_id: Int,
) -> Result(
  #(
    Spell,
    List(activate.ActivateEffect),
    List(activate.UsedUnitDespawn),
    activate.Dropped,
    spell_plan.Limits,
  ),
  Answer,
) {
  case activate.planned_of(activations:, spell4_id:) {
    Error(Nil) | Ok(activate.NoSpell4Row) ->
      Error(
        Ok(
          #(cast, [
            cast_frame.refused(
              client_cast_id:,
              spell4_id:,
              result: cast_result.SpellUnknown,
            ),
          ]),
        ),
      )
    Ok(activate.CannotBePlanned(why:)) ->
      Error(cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id:,
        key: UnbuiltSpell(spell4_id:),
        result: cast_result.IllegalSpellCast,
        why: "cannot be planned: " <> why,
      ))
    Ok(activate.Planned(spell:, effects:, despawns:, dropped:, limits:, ..)) ->
      Ok(#(spell, effects, despawns, dropped, limits))
  }
}

/// The caster's 0x943, the use of an item the client sends from StartItemUseCast
/// (`opcode.0x943`), decided: the client's cast of the item's spell at the unit
/// it names. `held_at` says which item the caster holds at a place, `check` is the client's
/// own checks that come before the spell's (genesis_prime/unit/spell/item_use `check`), and
/// `late_check` those that come after it (`late_check`, given the target's checklist index),
/// `target_of` says what the unit the message names is to the caster's
/// connection, and `in_cast_group` whether the unit is in a TargetGroup (the spell's cast
/// group, which the client does not test). A use the client would not have sent ends the
/// connection; one it sends and refuses is refused with its result; one the server has no
/// plan for is refused as not built. An item whose spell is cast on its user (a Caster kind,
/// `shortcut_spell.item_spell_of`) casts it on the caster as any cast of the caster's does,
/// its press's target not read, and its heals and absorbs read the passed-in value at the
/// item's level (`item_cast_of`); the others run as an activate cast does, and the go raises
/// `Activated` for the unit. The answer is
/// `Frames` for a refusal and for a press whose client cast id is not above the highest the
/// state took (`press_refused`), which start nothing and spend nothing, and `Started` for
/// a press that passed every check: the checks are made here, at the press, and the cast is
/// made by `item_started` when the connection has the store's answer to the item's spend, at
/// that time.
pub fn use_item(
  cast cast: State,
  press press: item_use_message.ItemUse,
  caster caster: Caster,
  held_at held_at: fn(ItemPlace) -> Option(ItemAtPlace),
  check check: fn(Item2Id, ItemPlace, fn(Int) -> prerequisite.Verdict) ->
    Result(item_use.Checked, item_use.Refusal),
  late_check late_check: fn(item_use.Checked, Int, Option(Int)) ->
    Result(Nil, cast_result.CastResult),
  activations activations: activate.Activations,
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  item_cast_of item_cast_of: fn(Item2Id) -> PressedFrom,
  target_of target_of: fn(Int) -> activate.Target,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
  caster_radius caster_radius: Float,
  now now: Now,
) -> Result(Used, Refusal) {
  let now_ms = now.monotonic_ms
  item_used(
    cast:,
    press:,
    caster:,
    held_at:,
    check:,
    late_check:,
    activations:,
    shortcuts:,
    item_cast_of:,
    target_of:,
    in_cast_group:,
    caster_radius:,
    now_ms:,
  )
  |> result.map(fn(decided) {
    case decided {
      ItemAnswered(taken:) -> {
        let #(after, effects) = item_settled(cast:, caster:, taken:, now_ms:)
        Frames(cast: after, effects:)
      }
      ItemChecked(press:, start:) -> Started(press:, start:)
    }
  })
}

/// The cast of an item whose press passed its checks (`use_item`), made at `now`: the
/// activate cast starts as an activate press's does, on the caster's state `cast` as the
/// press found it, with every time of it taken from `now`, then the press's id is recorded
/// (`press_refused`). No check is made again: the press's checks decided that the use
/// starts, and `start` kept what they found.
pub fn item_started(
  cast cast: State,
  start start: ActivationStart,
  now now: Now,
) -> #(State, List(Effect)) {
  let now_ms = now.monotonic_ms
  let #(after, effects) =
    item_settled(
      cast:,
      caster: start.caster,
      taken: activation_begun(cast:, now_ms:, start:),
      now_ms:,
    )
  #(
    cast_state.press_recorded(cast: after, client_cast_id: start.client_cast_id),
    effects,
  )
}

/// What an item's press did to `cast`, `taken`, with the held ability cast again when it
/// left nothing in its way (`continued`) and the input's events settled (`settled`).
fn item_settled(
  cast cast: State,
  caster caster: Caster,
  taken taken: #(State, List(Effect)),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let taken = continued(taken:, caster:, now_ms:)
  settled(cast:, fired: False, own: [], step: fn() { taken })
}

/// What `item_used` decided: the state and effects of an answer that starts nothing, or
/// the press and the start of the cast it passed.
type ItemDecided {
  ItemAnswered(taken: #(State, List(Effect)))
  ItemChecked(press: ItemPress, start: ActivationStart)
}

fn item_used(
  cast cast: State,
  press press: item_use_message.ItemUse,
  caster caster: Caster,
  held_at held_at: fn(ItemPlace) -> Option(ItemAtPlace),
  check check: fn(Item2Id, ItemPlace, fn(Int) -> prerequisite.Verdict) ->
    Result(item_use.Checked, item_use.Refusal),
  late_check late_check: fn(item_use.Checked, Int, Option(Int)) ->
    Result(Nil, cast_result.CastResult),
  activations activations: activate.Activations,
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  item_cast_of item_cast_of: fn(Item2Id) -> PressedFrom,
  target_of target_of: fn(Int) -> activate.Target,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
) -> Result(ItemDecided, Refusal) {
  use <- bool.guard(
    when: press.client_cast_id == 0,
    return: Error(NoClientCastId),
  )
  let client_cast_id = press.client_cast_id
  use <- bool.guard(
    when: cast_state.press_refused(cast:, client_cast_id:),
    return: Ok(ItemAnswered(taken: #(cast, []))),
  )
  let unit_id = press.target_unit_id
  let target = target_of(unit_id)
  let refusal = fn(spell4_id, result) {
    framed(
      Ok(#(cast, [cast_frame.refused(client_cast_id:, spell4_id:, result:)])),
    )
  }
  case held_at(press.item) {
    None -> refusal(0, cast_result.ItemBad)
    Some(ItemAtPlace(item2_id: item, charges:)) ->
      case
        check(
          item,
          press.second_item,
          activate.checker(
            activations:,
            subject: cast_tick.subject_of(cast:, caster:),
          ),
        )
      {
        Error(item_use.NoItemSpell) -> Error(NoItemSpell)
        Error(item_use.NotSentByClient) -> Error(NotSentByClient)
        Error(item_use.Declined(spell4_id:, result:)) ->
          refusal(spell4_id.value, result)
        Error(item_use.UnreadPrerequisite(spell4_id:, prerequisite_type:)) ->
          framed(cast_press.not_built_refusal(
            cast:,
            client_cast_id:,
            spell4_id: spell4_id.value,
            key: UnreadItemPrerequisite(prerequisite_type:),
            result: cast_result.IllegalSpellCast,
            why: "is gated by a prerequisite of the type "
              <> int.to_string(prerequisite_type)
              <> ", which the server does not read",
          ))
        Ok(item_checked) ->
          item_spell_cast(
            cast:,
            caster:,
            caster_radius:,
            now_ms:,
            client_cast_id:,
            unit_id:,
            target:,
            activations:,
            shortcuts:,
            item:,
            place: press.item,
            item_cast_of:,
            in_cast_group:,
            spell4_id: item_checked.spell4_id.value,
            level_refusal: item_use.level_refusal(
              checked: item_checked,
              player_level: caster.player.level,
            ),
            late: fn() {
              late_check(
                item_checked,
                charges,
                // Another player's unit has no checklist index: the client's quest check
                // reads -1 for it (`0x140398cc0`).
                case target {
                  activate.Usable(checklist_index:, ..) -> Some(checklist_index)
                  activate.AnotherPlayer -> Some(-1)
                  activate.Unseen -> None
                },
              )
            },
          )
          |> result.map(fn(checked) {
            case checked {
              #(ActivationPassed(start:), gives) ->
                ItemChecked(
                  press: ItemPress(
                    client_cast_id:,
                    spell4_id: item_checked.spell4_id.value,
                    place: press.item,
                    gives:,
                  ),
                  start:,
                )
              #(ActivationAnswered(taken:), _) -> ItemAnswered(taken:)
            }
          })
      }
  }
}

/// What a press of an activate cast came to: a cast it started (`accepted_and_started`'s
/// `start`), or an answer to the press, a refusal's frame, that started none.
type Pressed {
  CastBegan(taken: #(State, List(Effect)))
  PressAnswered(taken: #(State, List(Effect)))
}

/// The state and effects of a press, whichever it came to.
fn pressed_taken(pressed pressed: Pressed) -> #(State, List(Effect)) {
  pressed.taken
}

/// A press the client's reader let through that was answered, not started: `taken` is
/// the refusal's state and effects.
fn answered_press(
  taken taken: Result(#(State, List(Effect)), Refusal),
) -> Result(Pressed, Refusal) {
  result.map(taken, PressAnswered)
}

fn framed(
  taken: Result(#(State, List(Effect)), Refusal),
) -> Result(ItemDecided, Refusal) {
  result.map(taken, ItemAnswered)
}

/// What the checks of an activate press came to: an answer that starts nothing, or the
/// start they let through (`activation_begun`).
type ActivationChecked {
  ActivationAnswered(taken: #(State, List(Effect)))
  ActivationPassed(start: ActivationStart)
}

fn activation_answered(
  taken taken: Result(#(State, List(Effect)), Refusal),
) -> Result(ActivationChecked, Refusal) {
  result.map(taken, ActivationAnswered)
}

/// The cast of an item's spell, which the item's checks let through (`item_used`): a spell
/// that is refused by its rows is answered 285 (`shortcut_spell.item_spell_of`), a Caster-kind
/// spell is cast on the user (`item_on_user`), a gathering tool's at the node the press names
/// (`tool_press.judged`), and a spell of any other kind goes to the unit the press names
/// (`item_on_a_unit`).
fn item_spell_cast(
  cast cast: State,
  caster caster: Caster,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  target target: activate.Target,
  activations activations: activate.Activations,
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  item item: Item2Id,
  place place: ItemPlace,
  item_cast_of item_cast_of: fn(Item2Id) -> PressedFrom,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
  spell4_id spell4_id: Int,
  level_refusal level_refusal: Option(cast_result.CastResult),
  late late: fn() -> Result(Nil, cast_result.CastResult),
) -> Result(#(ActivationChecked, ItemGives), Refusal) {
  let refusal = fn(spell4_id, result) {
    Ok(
      ActivationAnswered(
        #(cast, [
          cast_frame.refused(client_cast_id:, spell4_id:, result:),
        ]),
      ),
    )
  }
  let giving_nothing = fn(checked) {
    result.map(checked, fn(checked) { #(checked, item_gives.nothing) })
  }
  case shortcut_spell.item_spell_of(shortcuts:, spell4_id:) {
    shortcut_spell.NotBuilt(why:) ->
      activation_answered(taken: cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id:,
        key: UnbuiltItemSpell(spell4_id:),
        result: cast_result.IllegalSpellCast,
        why:,
      ))
      |> giving_nothing
    shortcut_spell.PlayedOnUser(spell:, gives:) ->
      item_on_user(
        cast:,
        caster:,
        now_ms:,
        client_cast_id:,
        spell:,
        from: item_cast_of(item),
        level_refusal:,
        primary_target: caster.unit_id,
        target_subject: None,
      )
      |> after_the_spells_checks(late:, spell4_id:, refusal:)
      |> result.try(fn(checked) {
        case checked {
          ActivationPassed(..) ->
            case
              teaches_nothing_new(
                teaches: gives.recipes,
                held: caster.schematics,
              ),
              ability_book.holds_every(
                collected: caster.collected,
                spell4_ids: gives.collected,
              )
            {
              True, _ -> refusal(spell4_id, cast_result.SchematicAlreadyKnown)
              // The client's own check of the press gives it for a mount (`0x1403b1f40`); for a
              // riding licence it is the server's choice.
              False, True -> refusal(spell4_id, cast_result.ItemAlreadyUnlocked)
              False, False -> Ok(checked)
            }
          ActivationAnswered(..) -> Ok(checked)
        }
      })
      |> result.map(fn(checked) { #(checked, gives) })
    shortcut_spell.PlayedAtAUnit(spell:) ->
      case
        tool_press.judged(cast:, caster:, spell:, place:, unit_id:, target:)
      {
        Error(tool_press.NotInToolSlot) ->
          Ok(
            ActivationAnswered(
              #(cast, [
                Log(
                  level: LogWarning,
                  text: "a use of a gathering tool that is not in the tool slot is dropped: Spell4 "
                    <> int.to_string(spell4_id),
                ),
              ]),
            ),
          )
        Error(tool_press.Answered(result:)) -> refusal(spell4_id, result)
        Ok(target_subject) ->
          item_on_user(
            cast:,
            caster:,
            now_ms:,
            client_cast_id:,
            spell:,
            from: item_cast_of(item),
            level_refusal:,
            primary_target: unit_id,
            target_subject: Some(target_subject),
          )
          |> after_the_spells_checks(late:, spell4_id:, refusal:)
      }
      |> giving_nothing
    shortcut_spell.OnAUnit ->
      item_on_a_unit(
        cast:,
        caster:,
        caster_radius:,
        now_ms:,
        client_cast_id:,
        unit_id:,
        target:,
        activations:,
        in_cast_group:,
        spell4_id:,
        level_refusal:,
        late:,
        refusal:,
      )
      |> after_the_spells_checks(late:, spell4_id:, refusal:)
      |> giving_nothing
  }
}

/// The checks StartItemUseCast makes once the spell's own checks have let the press through
/// (`item_use.late_check`: charges, quest; the level, which the client refuses inside the
/// spell's own checks, is `item_use.level_refusal`, passed to the press check): the answer of `checked` when it is a
/// refusal, else the first of these that refuses. Nothing is spent before the cast starts,
/// so a refusal here leaves the state as it was.
fn after_the_spells_checks(
  checked checked: Result(ActivationChecked, Refusal),
  late late: fn() -> Result(Nil, cast_result.CastResult),
  spell4_id spell4_id: Int,
  refusal refusal: fn(Int, cast_result.CastResult) ->
    Result(ActivationChecked, Refusal),
) -> Result(ActivationChecked, Refusal) {
  use found <- result.try(checked)
  case found {
    ActivationPassed(..) ->
      case late() {
        Ok(Nil) -> checked
        Error(result) -> refusal(spell4_id, result)
      }
    ActivationAnswered(..) -> checked
  }
}

/// Whether an item that teaches recipes teaches none the player lacks: refused 180
/// (SchematicAlreadyKnown, Spell4CastResult row 180), after the spell's checks and the
/// quest's, before the spend. The client never produces 180, so when to send it is the
/// server's choice.
fn teaches_nothing_new(
  teaches teaches: List(Int),
  held held: Set(Int),
) -> Bool {
  teaches != [] && list.all(teaches, set.contains(held, _))
}

/// The cast of an item's spell as the caster's own cast under the verdict every cast meets:
/// on the user, which the press's target does not enter (the client's picker gives the caster
/// for a Caster kind, `0x14055bdc0`), or, for a gathering tool, on the node `primary_target`
/// with its `target_subject`.
fn item_on_user(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  spell spell: Spell,
  from from: PressedFrom,
  level_refusal level_refusal: Option(cast_result.CastResult),
  primary_target primary_target: Int,
  target_subject target_subject: Option(prerequisite.Subject),
) -> Result(ActivationChecked, Refusal) {
  let spell = cast_press.shortcut_spell_of(spell:)
  let role =
    Shortcut(interaction: cast_press.interaction_of(spell:), aimed: None, from:)
  case
    press_checked(
      cast:,
      caster:,
      now_ms:,
      client_cast_id:,
      spell:,
      role:,
      target_subject:,
      level_refusal:,
    )
  {
    Error(taken) -> activation_answered(taken:)
    Ok(paid) ->
      Ok(
        ActivationPassed(ActivationStart(
          client_cast_id:,
          caster:,
          spell:,
          role:,
          primary_target:,
          dropped: activate.Dropped(
            signals: [],
            despawns: [],
            unit_states: [],
            left_out: [],
          ),
          paid:,
        )),
      )
  }
}

/// The cast of an item's spell at the unit the press names, which the creature's activate
/// cast plays: refused as not built when the spell has no Activate and no
/// QuestAdvanceObjective effect, refused 91 for a unit not shown and 100 for another player.
/// At a creature the target's life and states come first
/// (`cast_press.target_state_refusal`), then 89 for a unit the spell's cast group refuses
/// (`activate.passes_cast_group`), else the activate cast of the unit, which refuses by
/// range (`0x1403b2240` tests in that order).
fn item_on_a_unit(
  cast cast: State,
  caster caster: Caster,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  target target: activate.Target,
  activations activations: activate.Activations,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
  spell4_id spell4_id: Int,
  level_refusal level_refusal: Option(cast_result.CastResult),
  late late: fn() -> Result(Nil, cast_result.CastResult),
  refusal refusal: fn(Int, cast_result.CastResult) ->
    Result(ActivationChecked, Refusal),
) -> Result(ActivationChecked, Refusal) {
  case activate.planned_of(activations:, spell4_id:) {
    Error(Nil) ->
      activation_answered(taken: cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id:,
        key: UnbuiltItemSpell(spell4_id:),
        result: cast_result.IllegalSpellCast,
        why: "has no Activate and no QuestAdvanceObjective effect, which is all the server plays of an item's spell cast at a unit",
      ))
    Ok(activate.NoSpell4Row) -> refusal(spell4_id, cast_result.SpellUnknown)
    Ok(activate.CannotBePlanned(why:)) ->
      activation_answered(taken: cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id:,
        key: UnbuiltItemSpell(spell4_id:),
        result: cast_result.IllegalSpellCast,
        why: "cannot be planned: " <> why,
      ))
    Ok(activate.Planned(
      spell:,
      effects:,
      despawns:,
      dropped:,
      limits:,
      cast_group_id:,
    )) ->
      // A creature's `withheld` and `ClosedLink` are what the client's interact menu does
      // not offer; an item's use never goes through that menu, and a closed link only
      // gates the objectives `by_item` leaves uncounted.
      case target {
        activate.Unseen -> refusal(spell4_id, cast_result.NoTarget)
        // The server's own 100 comes after the client's quest check, which reads -1 for
        // another player's unit.
        activate.AnotherPlayer ->
          refusal(spell4_id, case late() {
            Error(result) -> result
            Ok(Nil) -> cast_result.TargetIsNotUseable
          })
        activate.Usable(
          creature_id:,
          spawn_id:,
          creature:,
          checklist_index:,
          body: unit,
          alive:,
          held:,
          ..,
        ) ->
          case cast_press.target_state_refusal(spell:, alive:, held:) {
            Some(result) -> refusal(spell4_id, result)
            None ->
              case
                item_cast_group(
                  cast:,
                  caster:,
                  client_cast_id:,
                  unit_id:,
                  spell4_id:,
                  cast_group_id:,
                  creature:,
                  checklist_index:,
                  activations:,
                  in_cast_group:,
                )
              {
                Error(taken) -> activation_answered(taken:)
                Ok(Nil) ->
                  activation_reached(
                    cast:,
                    caster:,
                    caster_radius:,
                    now_ms:,
                    client_cast_id:,
                    unit_id:,
                    creature_id:,
                    spawn_id:,
                    checklist_index:,
                    creature:,
                    target: unit,
                    alive:,
                    by_item: True,
                    spell:,
                    cast_time_ms: spell.cast_time_ms,
                    effects:,
                    despawns:,
                    dropped:,
                    limits:,
                    level_refusal:,
                  )
              }
          }
      }
  }
}

/// The client's cast-group check of an item's spell at a creature (`activate.passes_cast_group`):
/// `Ok` when the cast goes on, else the answer to the press.
fn item_cast_group(
  cast cast: State,
  caster caster: Caster,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  spell4_id spell4_id: Int,
  cast_group_id cast_group_id: Int,
  creature creature: activate.Creature,
  checklist_index checklist_index: Int,
  activations activations: activate.Activations,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
) -> Result(Nil, Result(#(State, List(Effect)), Refusal)) {
  case
    cast_group_of(
      cast:,
      caster:,
      activations:,
      unit_id:,
      spell4_id:,
      cast_group_id:,
      creature:,
      checklist_index:,
      in_cast_group:,
    )
  {
    activate.InCastGroup -> Ok(Nil)
    activate.OutsideCastGroup ->
      Error(
        Ok(
          #(cast, [
            cast_frame.refused(
              client_cast_id:,
              spell4_id:,
              result: cast_result.TargetGroup,
            ),
          ]),
        ),
      )
    activate.CastGroupUnread(prerequisite_type:) ->
      Error(cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id:,
        key: UnreadPrerequisite(prerequisite_type:),
        result: cast_result.IllegalSpellCast,
        why: "of a creature activates through a prerequisite of the type "
          <> int.to_string(prerequisite_type)
          <> ", which the server does not read",
      ))
  }
}

/// The caster's 0x9d, the press of the button a type 11 objective gave it (`opcode.0x9d`),
/// decided. A spell the caster holds no button for is refused with result 1
/// (`UnableToCreateSpell`), as the client refuses a press of a shortcut it does not hold
/// (`0x14039b340`); one of the self-aimed spells the objectives name casts on the caster
/// as any cast does, and its first go raises `ShortcutCast`. A spell that takes a unit
/// (targetType 1, 3, 5 or 8) is checked against the unit the press names in the order the
/// client checks it (`aimed_shortcut`) and starts on that unit; its first go raises
/// `ShortcutCast` with the unit. `target_of` says what a unit the press names is,
/// `in_cast_group` whether a unit is in a TargetGroup, and `activations` hold the
/// creatures' activate picks, which a cast group reads.
pub fn shortcut(
  cast cast: State,
  press press: cast_objective_ability.CastObjectiveAbility,
  caster caster: Caster,
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  held held: Set(Int),
  activations activations: activate.Activations,
  target_of target_of: fn(Int) -> activate.Target,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
  caster_radius caster_radius: Float,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  shortcut_pressed(
    cast:,
    press:,
    caster:,
    shortcuts:,
    held:,
    activations:,
    target_of:,
    in_cast_group:,
    caster_radius:,
    now_ms:,
  )
  |> result.map(fn(taken) { continued(taken:, caster:, now_ms:) })
  |> result.map(fn(taken) {
    settled(cast:, fired: False, own: [], step: fn() { taken })
  })
}

fn shortcut_pressed(
  cast cast: State,
  press press: cast_objective_ability.CastObjectiveAbility,
  caster caster: Caster,
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  held held: Set(Int),
  activations activations: activate.Activations,
  target_of target_of: fn(Int) -> activate.Target,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Refusal) {
  use <- bool.guard(
    when: press.client_cast_id == 0,
    return: Error(NoClientCastId),
  )
  let client_cast_id = press.client_cast_id
  let spell4_id = press.spell4_id
  let refusal = fn(result) {
    Ok(#(cast, [cast_frame.refused(client_cast_id:, spell4_id:, result:)]))
  }
  use <- bool.guard(
    when: !set.contains(held, spell4_id),
    return: refusal(cast_result.UnableToCreateSpell),
  )
  case shortcut_spell.planned_of(shortcuts:, spell4_id:) {
    Error(Nil) | Ok(shortcut_spell.NoSpell4Row) ->
      refusal(cast_result.SpellUnknown)
    Ok(shortcut_spell.CannotBePlanned(why:)) ->
      cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id:,
        key: UnbuiltShortcut(spell4_id:),
        result: cast_result.IllegalSpellCast,
        why: "cannot be planned: " <> why,
      )
    Ok(shortcut_spell.Planned(spell:)) ->
      accepted_press(
        cast:,
        caster:,
        now_ms:,
        client_cast_id:,
        spell: cast_press.shortcut_spell_of(spell:),
        primary_target: caster.unit_id,
        role: Shortcut(
          interaction: cast_press.interaction_of(spell:),
          aimed: None,
          from: QuestButton,
        ),
        target_subject: None,
        dropping: fn(cast) { #(cast, []) },
      )
      |> result.map(pressed_taken)
    Ok(shortcut_spell.Aimed(spell:, aim:)) ->
      aimed_shortcut(
        cast:,
        caster:,
        caster_radius:,
        now_ms:,
        client_cast_id:,
        unit_id: press.target_unit_id,
        spell:,
        aim:,
        activations:,
        target_of:,
        in_cast_group:,
      )
  }
}

/// A press of a quest button's spell that takes a unit, at the unit the press names,
/// refused in the order the client's checks give (`0x1403ae8c0`, `0x1403b2240`,
/// `0x1403b44b0`): 91 for no unit or one the picture does not show; 32 for the caster
/// itself; 106 or 107 and 108 for the unit's life and combat; 102 for a player the spell
/// refuses (answered first for a player, whose life and combat are not held); 89 for a
/// unit outside the spell's cast group; the result of the first crowd-control state the
/// unit holds that the spell's target row masks (122 for Stun, and so on); the range's
/// 104, 105 or 183, measured with the spell's own limits; then the spell's CasterCast and TargetCast (151, 281), read as
/// any cast's with the unit as the TargetCast's first unit. Then started on
/// the unit. A player or the caster itself reaches the client's player faction test, which
/// the server does not build, and another player's life and combat are not held: those
/// are refused 285 as not built. The target's zone (140) and vital (98) states are not
/// checked.
fn aimed_shortcut(
  cast cast: State,
  caster caster: Caster,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  spell spell: Spell,
  aim aim: shortcut_spell.Aim,
  activations activations: activate.Activations,
  target_of target_of: fn(Int) -> activate.Target,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
) -> Result(#(State, List(Effect)), Refusal) {
  let press =
    AimedPress(
      cast:,
      caster:,
      caster_radius:,
      now_ms:,
      client_cast_id:,
      unit_id:,
      spell:,
      aim:,
      activations:,
      in_cast_group:,
      held: [],
      unit_states: [],
    )
  case unit_id == caster.unit_id, target_of(unit_id) {
    True, _ -> cast_press.aimed_at_the_caster(press:)
    False, activate.Unseen ->
      cast_press.press_refused(press:, result: cast_result.NoTarget)
    False, activate.AnotherPlayer -> cast_press.aimed_at_a_player(press:)
    False,
      activate.Usable(
        creature_id:,
        faction_id:,
        creature:,
        checklist_index:,
        body:,
        alive:,
        in_combat:,
        held:,
        unit_states:,
        barred:,
        ..,
      )
    ->
      aimed_at_a_creature(
        press: AimedPress(..press, held:, unit_states:),
        creature_id:,
        faction_id:,
        creature:,
        checklist_index:,
        target_body: body,
        alive:,
        in_combat:,
        barred:,
      )
  }
}

/// A creature or object: the unit states it is shown to hold, then life, then combat, then
/// the crowd-control states it holds, then cast group and range, then the spell's own
/// conditions and the start. The unit-state test comes first where the client's own
/// invulnerability result does (`0x1403b2240` line 44, result 96, before every other target
/// check); that 306 and 308 stand in the same place is a server guess.
fn aimed_at_a_creature(
  press press: AimedPress,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
  creature creature: activate.Creature,
  checklist_index checklist_index: Int,
  target_body target_body: activate.Body,
  alive alive: Bool,
  in_combat in_combat: Bool,
  barred barred: Bool,
) -> Result(#(State, List(Effect)), Refusal) {
  use <- bool.lazy_guard(when: barred, return: fn() {
    cast_press.press_refused(press:, result: cast_result.TradeskillTier)
  })
  use <- cast_press.unit_state_refusal(press:)
  case cast_press.life_and_combat_refusal(press:, alive:, in_combat:) {
    Some(result) -> cast_press.press_refused(press:, result:)
    None -> {
      use <- cast_press.target_held(press:)
      aimed_in_group(
        press:,
        creature_id:,
        faction_id:,
        creature:,
        checklist_index:,
        target_body:,
        alive:,
        in_combat:,
      )
    }
  }
}

fn aimed_in_group(
  press press: AimedPress,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
  creature creature: activate.Creature,
  checklist_index checklist_index: Int,
  target_body target_body: activate.Body,
  alive alive: Bool,
  in_combat in_combat: Bool,
) -> Result(#(State, List(Effect)), Refusal) {
  case
    cast_group_of(
      cast: press.cast,
      caster: press.caster,
      activations: press.activations,
      unit_id: press.unit_id,
      spell4_id: press.spell.spell4_id.value,
      cast_group_id: press.aim.cast_group_id,
      creature:,
      checklist_index:,
      in_cast_group: press.in_cast_group,
    )
  {
    activate.InCastGroup ->
      aimed_in_range(
        press:,
        creature_id:,
        faction_id:,
        checklist_index:,
        target_body:,
        alive:,
        in_combat:,
      )
    activate.OutsideCastGroup ->
      cast_press.press_refused(press:, result: cast_result.TargetGroup)
    activate.CastGroupUnread(prerequisite_type:) ->
      cast_press.press_unbuilt(
        press:,
        key: UnreadShortcutPick(prerequisite_type:),
        why: "names a creature whose activate pick rests on a prerequisite of the type "
          <> int.to_string(prerequisite_type)
          <> ", which the server does not read",
      )
  }
}

/// The client's cast-group check of a cast of `spell4_id` at the creature `unit_id`: the
/// creature's activate pick for the caster, read as `activate.passes_cast_group` needs it.
fn cast_group_of(
  cast cast: State,
  caster caster: Caster,
  activations activations: activate.Activations,
  unit_id unit_id: Int,
  spell4_id spell4_id: Int,
  cast_group_id cast_group_id: Int,
  creature creature: activate.Creature,
  checklist_index checklist_index: Int,
  in_cast_group in_cast_group: fn(Int, Int) -> Bool,
) -> activate.CastGroup {
  activate.passes_cast_group(
    spell4_id:,
    cast_group_id:,
    creature:,
    picked: activate.pick(
      creature:,
      default_spell: activations.default_spell,
      check: activate.checker(
        activations:,
        subject: cast_press.subject_for_use(
          cast:,
          caster:,
          unit_id:,
          checklist_index:,
        ),
      ),
    ),
    in_cast_group: in_cast_group(_, unit_id),
  )
}

fn aimed_in_range(
  press press: AimedPress,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
  checklist_index checklist_index: Int,
  target_body target_body: activate.Body,
  alive alive: Bool,
  in_combat in_combat: Bool,
) -> Result(#(State, List(Effect)), Refusal) {
  case
    activate.range_of(
      limits: press.aim.limits,
      caster: activate.Body(
        place: press.caster.place,
        radius: press.caster_radius,
      ),
      target: target_body,
    )
  {
    activate.TooClose ->
      cast_press.press_refused(press:, result: cast_result.TargetRangeMin)
    activate.TooFar ->
      cast_press.press_refused(press:, result: cast_result.TargetRangeMax)
    activate.TooHigh ->
      cast_press.press_refused(press:, result: cast_result.TargetRangeVertical)
    activate.Within ->
      accepted_press(
        cast: press.cast,
        caster: press.caster,
        now_ms: press.now_ms,
        client_cast_id: press.client_cast_id,
        spell: cast_press.shortcut_spell_of(spell: press.spell),
        primary_target: press.unit_id,
        role: Shortcut(
          interaction: cast_press.interaction_of(spell: press.spell),
          aimed: Some(PressedAt(unit_id: press.unit_id, alive_at_press: alive)),
          from: QuestButton,
        ),
        target_subject: Some(cast_tick.target_subject_of(
          cast: press.cast,
          caster: press.caster,
          unit_id: press.unit_id,
          creature_id:,
          faction_id:,
          checklist_index:,
          in_combat:,
          dead: !alive,
          cc_states: list.map(press.held, crowd_control_state.to_value),
          place: target_body.place,
        )),
        dropping: fn(cast) { #(cast, []) },
      )
      |> result.map(pressed_taken)
  }
}

/// The caster's 0xb3, the client's use of a unit whose creature has no activate spell
/// (`opcode.0xb3`, `0x14039d4a0`): no cast and no delay, so the use is `Activated` at
/// once. `unit_of` says what the unit the message names is, or `Error(Nil)` for a unit
/// that is no creature or object the caster's client shows. The client sends 0xb3 only
/// from its click of an offered interaction within reach (`0x14039d2c0`, the unit's
/// `UsedUnit.limits`) and only when the creature's pick is spell 0 (`0x14039d510`),
/// so a dead creature, a unit out of reach, one the server does not offer, one whose pick is
/// a spell and one the server cannot pick for are logged and change nothing.
pub fn activate_unit(
  cast cast: State,
  used used: client_activate_unit.ClientActivateUnit,
  caster caster: Caster,
  activations activations: activate.Activations,
  unit_of unit_of: fn(Int) -> Result(UsedUnit, Nil),
  caster_radius caster_radius: Float,
) -> List(Effect) {
  let unit_id = used.unit_id
  let declined = fn(why) {
    [
      Log(
        level: LogWarning,
        text: "the use of unit "
          <> int.to_string(unit_id)
          <> " (0xb3) "
          <> why
          <> ": it counts for nothing",
      ),
    ]
  }
  case unit_of(unit_id) {
    Error(Nil) -> declined("names no creature or object the client shows")
    Ok(UsedUnit(alive: False, ..)) ->
      declined("names a creature that is dead: its interaction is not offered")
    Ok(UsedUnit(link: activate.ClosedLink, ..)) ->
      declined(
        "names a creature whose link to an objective is closed: the client offers it nothing",
      )
    Ok(UsedUnit(link: activate.UnreadLink(prerequisite_type:), ..)) ->
      declined(
        "names a creature whose link to an objective rests on a prerequisite of the type "
        <> int.to_string(prerequisite_type)
        <> ", which the server does not read",
      )
    Ok(UsedUnit(
      creature_id:,
      creature:,
      checklist_index:,
      body: unit,
      offered:,
      limits:,
      link: activate.NoLink,
      ..,
    ))
    | Ok(UsedUnit(
        creature_id:,
        creature:,
        checklist_index:,
        body: unit,
        offered:,
        limits:,
        link: activate.OpenLink,
        ..,
      )) ->
      case
        activate.range_of(
          limits:,
          caster: activate.Body(place: caster.place, radius: caster_radius),
          target: unit,
        ),
        offered
      {
        activate.Within, True -> {
          let subject =
            cast_press.subject_for_use(
              cast:,
              caster:,
              unit_id:,
              checklist_index:,
            )
          case
            activate.pick(
              creature:,
              default_spell: activations.default_spell,
              check: activate.checker(activations:, subject:),
            )
          {
            activate.NoActivateSpell -> [
              Activated(
                unit_id:,
                creature_id:,
                alive_at_press: True,
                by_item: False,
                cast_id: None,
              ),
            ]
            activate.Picked(spell4_id:) ->
              declined(
                "names a creature whose activate spell is "
                <> int.to_string(spell4_id)
                <> ", which the client casts with 0x97",
              )
            activate.Unread(prerequisite_type:) ->
              declined(
                "names a creature that activates through a prerequisite of the type "
                <> int.to_string(prerequisite_type)
                <> ", which the server does not read",
              )
          }
        }
        activate.Within, False ->
          declined(
            "names a unit that is not offered: no open objective with its bit clear and no path mission counts a use of it, and it is no exit",
          )
        activate.TooClose, _ | activate.TooFar, _ | activate.TooHigh, _ ->
          declined("names a unit out of the interaction range")
      }
  }
}

fn activation_pressed(
  cast cast: State,
  press press: cast_activate.CastActivate,
  caster caster: Caster,
  activations activations: activate.Activations,
  target_of target_of: fn(Int) -> activate.Target,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Refusal) {
  use <- bool.guard(
    when: press.client_cast_id == 0,
    return: Error(NoClientCastId),
  )
  let client_cast_id = press.client_cast_id
  let refusal = fn(spell4_id, result) {
    Ok(#(cast, [cast_frame.refused(client_cast_id:, spell4_id:, result:)]))
  }
  case
    pressable(
      cast:,
      client_cast_id:,
      unit_id: press.target_unit_id,
      kind: "activate",
      target: target_of(press.target_unit_id),
    )
  {
    Error(answered) -> answered
    Ok(Pressable(
      creature_id:,
      spawn_id:,
      creature:,
      checklist_index:,
      body: target,
      alive:,
      held:,
    )) -> {
      let subject =
        cast_press.subject_for_use(
          cast:,
          caster:,
          unit_id: press.target_unit_id,
          checklist_index:,
        )
      let picked =
        activate.pick(
          creature:,
          default_spell: activations.default_spell,
          check: activate.checker(activations:, subject:),
        )
      case picked {
        activate.NoActivateSpell -> refusal(0, cast_result.TargetIsNotUseable)
        activate.Unread(prerequisite_type:) ->
          cast_press.not_built_refusal(
            cast:,
            client_cast_id:,
            spell4_id: 0,
            key: UnreadPrerequisite(prerequisite_type:),
            result: cast_result.IllegalSpellCast,
            why: "of a creature activates through a prerequisite of the type "
              <> int.to_string(prerequisite_type)
              <> ", which the server does not read",
          )
        activate.Picked(spell4_id:) ->
          case
            activation_plan(cast:, client_cast_id:, activations:, spell4_id:)
          {
            Error(answered) -> answered
            Ok(#(spell, effects, despawns, dropped, limits)) ->
              activation_in_range(
                cast:,
                caster:,
                caster_radius:,
                now_ms:,
                client_cast_id:,
                unit_id: press.target_unit_id,
                creature_id:,
                spawn_id:,
                checklist_index:,
                creature:,
                target:,
                alive:,
                held:,
                by_item: False,
                spell:,
                cast_time_ms: activate.cast_time_for(
                  creature:,
                  spell4_id: spell.spell4_id.value,
                ),
                effects:,
                despawns:,
                dropped:,
                limits:,
              )
          }
      }
    }
  }
}

/// A unit an activate or bind press may go on with: its Creature2 row and what the checks that
/// follow read of it.
type Pressable {
  Pressable(
    creature_id: Int,
    spawn_id: SpawnId,
    creature: activate.Creature,
    checklist_index: Int,
    body: activate.Body,
    alive: Bool,
    held: List(CrowdControlState),
  )
}

/// What a press of kind `kind` ("activate" or "bind") finds at the unit it names: a unit the
/// press goes on with, or the answer that ends it at once, a refusal's frame. A unit the client
/// offers the press nothing for (hostile, in combat, behind a closed link) is refused with one
/// log line, since the client would not have sent the press (`not_offered`).
fn pressable(
  cast cast: State,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  kind kind: String,
  target target: activate.Target,
) -> Result(Pressable, Result(#(State, List(Effect)), Refusal)) {
  let refusal = fn(result) {
    Error(
      Ok(#(cast, [cast_frame.refused(client_cast_id:, spell4_id: 0, result:)])),
    )
  }
  case target {
    activate.Unseen -> refusal(cast_result.CasterMustHaveTarget)
    activate.AnotherPlayer -> refusal(cast_result.NoTarget)
    activate.Usable(withheld: Some(withheld), ..) ->
      Error(
        not_offered(
          cast:,
          client_cast_id:,
          unit_id:,
          kind:,
          why: case withheld {
            activate.HostileToPlayer -> "names a unit hostile to the player"
            activate.InCombat -> "names a unit in combat"
          },
        ),
      )
    activate.Usable(link: activate.ClosedLink, ..) ->
      Error(not_offered(
        cast:,
        client_cast_id:,
        unit_id:,
        kind:,
        why: "names a creature whose link to an objective is closed",
      ))
    activate.Usable(link: activate.UnreadLink(prerequisite_type:), ..) ->
      Error(cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id: 0,
        key: UnreadLinkPrerequisite(prerequisite_type:),
        result: cast_result.IllegalSpellCast,
        why: "of a creature whose link to an objective rests on a prerequisite of the type "
          <> int.to_string(prerequisite_type)
          <> ", which the server does not read",
      ))
    activate.Usable(
      creature_id:,
      spawn_id:,
      creature:,
      checklist_index:,
      link: activate.NoLink,
      body:,
      alive:,
      held:,
      ..,
    )
    | activate.Usable(
        creature_id:,
        spawn_id:,
        creature:,
        checklist_index:,
        link: activate.OpenLink,
        body:,
        alive:,
        held:,
        ..,
      ) ->
      Ok(Pressable(
        creature_id:,
        spawn_id:,
        creature:,
        checklist_index:,
        body:,
        alive:,
        held:,
      ))
  }
}

/// The answer to a press of kind `kind` at a unit the client offers it nothing for: a warning
/// that says `why`, and the refusal 0x7fc with TargetIsNotUseable.
fn not_offered(
  cast cast: State,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  kind kind: String,
  why why: String,
) -> Result(#(State, List(Effect)), Refusal) {
  Ok(
    #(cast, [
      Log(
        level: LogWarning,
        text: "the "
          <> kind
          <> " cast of unit "
          <> int.to_string(unit_id)
          <> " "
          <> why
          <> ": the client offers it nothing, so it is refused with "
          <> int.to_string(cast_result.to_value(cast_result.TargetIsNotUseable)),
      ),
      cast_frame.refused(
        client_cast_id:,
        spell4_id: 0,
        result: cast_result.TargetIsNotUseable,
      ),
    ]),
  )
}

/// An activate cast of a planned spell at a creature or object, for the cast time given:
/// refused by the target's life and states (`cast_press.target_state_refusal`), then with the range's
/// result when the caster stands out of the limits the creature and the spell hold, else
/// started (`0x1403b2240` tests the life and the states before the range).
fn activation_in_range(
  cast cast: State,
  caster caster: Caster,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  spawn_id spawn_id: SpawnId,
  checklist_index checklist_index: Int,
  creature creature: activate.Creature,
  target target: activate.Body,
  alive alive: Bool,
  held held: List(CrowdControlState),
  by_item by_item: Bool,
  spell spell: Spell,
  cast_time_ms cast_time_ms: Int,
  effects effects: List(activate.ActivateEffect),
  despawns despawns: List(activate.UsedUnitDespawn),
  dropped dropped: activate.Dropped,
  limits limits: spell_plan.Limits,
) -> Result(#(State, List(Effect)), Refusal) {
  activation_decided(
    cast:,
    caster:,
    caster_radius:,
    now_ms:,
    client_cast_id:,
    unit_id:,
    creature_id:,
    spawn_id:,
    checklist_index:,
    creature:,
    target:,
    alive:,
    held:,
    by_item:,
    spell:,
    cast_time_ms:,
    effects:,
    despawns:,
    dropped:,
    limits:,
  )
  |> result.map(fn(checked) {
    case checked {
      ActivationAnswered(taken:) -> taken
      ActivationPassed(start:) -> activation_begun(cast:, now_ms:, start:)
    }
  })
}

/// What the checks of an activate cast of a planned spell came to, before it is started: the
/// refusal by the target's life and states, then the range's, else the start the checks let
/// through (`activation_reached`).
fn activation_decided(
  cast cast: State,
  caster caster: Caster,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  spawn_id spawn_id: SpawnId,
  checklist_index checklist_index: Int,
  creature creature: activate.Creature,
  target target: activate.Body,
  alive alive: Bool,
  held held: List(CrowdControlState),
  by_item by_item: Bool,
  spell spell: Spell,
  cast_time_ms cast_time_ms: Int,
  effects effects: List(activate.ActivateEffect),
  despawns despawns: List(activate.UsedUnitDespawn),
  dropped dropped: activate.Dropped,
  limits limits: spell_plan.Limits,
) -> Result(ActivationChecked, Refusal) {
  case cast_press.target_state_refusal(spell:, alive:, held:) {
    Some(result) ->
      Ok(
        ActivationAnswered(
          #(cast, [
            cast_frame.refused(
              client_cast_id:,
              spell4_id: spell.spell4_id.value,
              result:,
            ),
          ]),
        ),
      )
    None ->
      activation_reached(
        cast:,
        caster:,
        caster_radius:,
        now_ms:,
        client_cast_id:,
        unit_id:,
        creature_id:,
        spawn_id:,
        checklist_index:,
        creature:,
        target:,
        alive:,
        by_item:,
        spell:,
        cast_time_ms:,
        effects:,
        despawns:,
        dropped:,
        limits:,
        level_refusal: None,
      )
  }
}

/// An activate cast whose target's life and states, and cast group, let it through: refused
/// with the range's result when the caster stands out of the limits the creature and the
/// spell hold, else checked through (`activation_checked`).
fn activation_reached(
  cast cast: State,
  caster caster: Caster,
  caster_radius caster_radius: Float,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  spawn_id spawn_id: SpawnId,
  checklist_index checklist_index: Int,
  creature creature: activate.Creature,
  target target: activate.Body,
  alive alive: Bool,
  by_item by_item: Bool,
  spell spell: Spell,
  cast_time_ms cast_time_ms: Int,
  effects effects: List(activate.ActivateEffect),
  despawns despawns: List(activate.UsedUnitDespawn),
  dropped dropped: activate.Dropped,
  limits limits: spell_plan.Limits,
  level_refusal level_refusal: Option(cast_result.CastResult),
) -> Result(ActivationChecked, Refusal) {
  let spell4_id = spell.spell4_id.value
  let refusal = fn(result) {
    Ok(
      ActivationAnswered(
        #(cast, [
          cast_frame.refused(client_cast_id:, spell4_id:, result:),
        ]),
      ),
    )
  }
  case
    activate.range_of(
      limits: activate.limits_for(creature:, spell4_id:, spell: limits),
      caster: activate.Body(place: caster.place, radius: caster_radius),
      target:,
    )
  {
    activate.TooClose -> refusal(cast_result.TargetRangeMin)
    activate.TooFar -> refusal(cast_result.TargetRangeMax)
    activate.TooHigh -> refusal(cast_result.TargetRangeVertical)
    activate.Within ->
      activation_checked(
        cast:,
        caster:,
        now_ms:,
        client_cast_id:,
        unit_id:,
        creature_id:,
        spawn_id:,
        checklist_index:,
        alive_at_press: alive,
        by_item:,
        spell: cast_press.activation_spell(spell:, cast_time_ms:),
        interaction: cast_press.interaction_of(spell:),
        effects:,
        despawns:,
        dropped:,
        level_refusal:,
      )
  }
}

/// The activate cast of `unit_id` under the same checks as a press of its spell: the verdict's
/// holds are refusals here, since the client does not send the cast again. A press that
/// passes keeps what the cast needs (`ActivationStart`), and `activation_begun` makes the cast
/// from it at the time the caller chooses.
fn activation_checked(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  spawn_id spawn_id: SpawnId,
  checklist_index checklist_index: Int,
  alive_at_press alive_at_press: Bool,
  by_item by_item: Bool,
  spell spell: Spell,
  interaction interaction: Interaction,
  effects effects: List(activate.ActivateEffect),
  despawns despawns: List(activate.UsedUnitDespawn),
  dropped dropped: activate.Dropped,
  level_refusal level_refusal: Option(cast_result.CastResult),
) -> Result(ActivationChecked, Refusal) {
  let activating =
    Activating(
      unit_id:,
      creature_id:,
      spawn_id:,
      checklist_index:,
      alive_at_press:,
      by_item:,
      effects:,
      despawns:,
      bind_point_id: None,
    )
  case
    press_checked(
      cast:,
      caster:,
      now_ms:,
      client_cast_id:,
      spell:,
      role: Activation(activating:, interaction:),
      target_subject: None,
      level_refusal:,
    )
  {
    Error(taken) -> activation_answered(taken:)
    Ok(paid) ->
      Ok(
        ActivationPassed(ActivationStart(
          client_cast_id:,
          caster:,
          spell:,
          role: Activation(activating:, interaction:),
          primary_target: unit_id,
          dropped:,
          paid:,
        )),
      )
  }
}

/// The activate cast a press that passed its checks starts (`activation_checked`), made at
/// `now_ms` on `cast`: the payments the accept takes, the rows the activation drops, the
/// cast's start and its first go when it has no wait.
fn activation_begun(
  cast cast: State,
  now_ms now_ms: Int,
  start start: ActivationStart,
) -> #(State, List(Effect)) {
  press_started(
    cast:,
    caster: start.caster,
    now_ms:,
    client_cast_id: start.client_cast_id,
    spell: start.spell,
    primary_target: start.primary_target,
    role: start.role,
    paid: start.paid,
    placed: None,
    dropping: fn(cast) {
      case start.role {
        Activation(activating: Activating(unit_id:, creature_id:, ..), ..) ->
          cast_press.rows_dropped(
            cast:,
            spell4_id: start.spell.spell4_id.value,
            unit_id:,
            creature_id:,
            dropped: start.dropped,
          )
        Child(..) | Base(..) | Stage(..) | Passive(..) | Shortcut(..) -> #(
          cast,
          [],
        )
      }
    },
  )
}

/// A cast the client sent a cast id for (an activate or a shortcut cast), under the same
/// checks as a press of its spell (`press_checked`), then started in `role` (`CastBegan`; a
/// refusal is `PressAnswered`). `dropping` is what the start leaves to log, after the
/// payments and before the start's own effects.
fn accepted_press(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  spell spell: Spell,
  primary_target primary_target: Int,
  role role: Role,
  target_subject target_subject: Option(prerequisite.Subject),
  dropping dropping: fn(State) -> #(State, List(Effect)),
) -> Result(Pressed, Refusal) {
  case
    press_checked(
      cast:,
      caster:,
      now_ms:,
      client_cast_id:,
      spell:,
      role:,
      target_subject:,
      level_refusal: None,
    )
  {
    Error(taken) -> answered_press(taken:)
    Ok(paid) ->
      Ok(
        CastBegan(press_started(
          cast:,
          caster:,
          now_ms:,
          client_cast_id:,
          spell:,
          primary_target:,
          role:,
          paid:,
          placed: None,
          dropping:,
        )),
      )
  }
}

/// The checks of a press of a cast the client sent a cast id for: the costs it pays when
/// every check lets it through, else the answer to the press, which starts nothing. The
/// verdict's holds are refusals, since the client does not send the cast again.
fn press_checked(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  spell spell: Spell,
  role role: Role,
  target_subject target_subject: Option(prerequisite.Subject),
  level_refusal level_refusal: Option(cast_result.CastResult),
) -> Result(Paid, Result(#(State, List(Effect)), Refusal)) {
  let spell4_id = spell.spell4_id.value
  let refusal = fn(result) {
    Error(
      Ok(#(cast, [cast_frame.refused(client_cast_id:, spell4_id:, result:)])),
    )
  }
  use <- bool.guard(
    when: cast_press.answer_is_out(cast:),
    return: refusal(cast_result.SpellAlreadyCasting),
  )
  case
    cast_press.verdict(
      cast:,
      caster:,
      spell:,
      now_ms:,
      is_release: False,
      target_subject:,
      level_refusal:,
    )
  {
    Refuse(result:) -> refusal(result)
    Hold(..) -> refusal(cast_result.SpellGlobalCooldown)
    HoldForCast -> refusal(cast_result.SpellAlreadyCasting)
    NotBuilt(result:, why:) ->
      Error(cast_press.not_built_refusal(
        cast:,
        client_cast_id:,
        spell4_id:,
        key: case role {
          Shortcut(..) -> UnbuiltShortcut(spell4_id:)
          Child(..) | Base(..) | Stage(..) | Passive(..) | Activation(..) ->
            UnbuiltSpell(spell4_id:)
        },
        result:,
        why:,
      ))
    Accept(paid:) -> Ok(paid)
  }
}

/// The start of a cast whose press passed its checks (`press_checked`), made at `now_ms`
/// on `cast`.
fn press_started(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  client_cast_id client_cast_id: Int,
  spell spell: Spell,
  primary_target primary_target: Int,
  role role: Role,
  paid paid: Paid,
  placed placed: Option(Place),
  dropping dropping: fn(State) -> #(State, List(Effect)),
) -> #(State, List(Effect)) {
  let #(taken, reserved) = case cast_cost.pays_at_accept(spell:) {
    True -> #(cast_cost.paying(payments: paid.payments), [])
    False -> #([], paid.payments)
  }
  let #(cast, started) =
    start(
      cast:,
      caster:,
      now_ms:,
      spell:,
      root: spell.spell4_id,
      parent: None,
      primary_target:,
      client_cast_id: Some(client_cast_id),
      role:,
      spent: paid.spent,
      reserved:,
      spending: None,
      placed:,
    )
  let #(cast, dropped) = dropping(cast)
  #(cast, list.flatten([taken, dropped, started]))
}

/// What an input did, with `StealthChanged` after its own effects when the caster's stealth
/// is not what it was in `cast`, the state before the input: one per input, however many
/// Stealth rows came and went. The input's events are recorded as pending, to be matched
/// against the held procs once the connection has drawn what they need
/// (`cast_proc.proc_draws_needed`, `procs_fire`), in this order: `own` are the input's own events,
/// then a heal and a receipt for each `Heal` change the input's effects start on the
/// caster, then the events the input raised as it ran (`UsesAbility` in `start`), then a
/// `SpendsResource` for each payment among its effects, then the stealth change. `step` is
/// the input's own work. An input that belongs to a fired cast (`fired`) adds no pending event
/// of any kind, though its effects run: its stealth change is still told to the client.
fn settled(
  cast cast: State,
  fired fired: Bool,
  own own: List(proc_event.Event),
  step step: fn() -> #(State, List(Effect)),
) -> #(State, List(Effect)) {
  let #(after, effects) = step()
  let #(stealth, moved) = case
    cast_state.stealthed(cast: after) == cast_state.stealthed(cast:)
  {
    True -> #([], [])
    False -> {
      let stealthed = cast_state.stealthed(cast: after)
      let change = case stealthed {
        True -> spell_plan.EnteredStealth
        False -> spell_plan.LeftStealth
      }
      #(
        [
          proc_event.Event(
            trigger: change,
            other_unit: None,
            spell: None,
            holder: None,
          ),
        ],
        [
          StealthChanged(stealthed:),
        ],
      )
    }
  }
  let before_count = list.length(cast.pending)
  let events = case fired {
    True -> []
    False ->
      list.flatten([
        own,
        cast_proc.heals_landed(before: cast, after:, effects:),
        list.drop(after.pending, before_count),
        cast_proc.resources_spent(effects:),
        stealth,
      ])
  }
  #(
    State(
      ..after,
      pending: list.append(list.take(after.pending, before_count), events),
    ),
    list.append(effects, moved),
  )
}

/// An input's result as `settled` makes it, with the held press and the held key's repeat
/// that the step's end let start (`released`, `continued`). They are the player's own
/// presses: when the step belongs to a fired cast, only the step's events are dropped, and
/// the press's start raises its own (`UsesAbility`, a spend, a stealth change) as it does
/// after any input.
fn settled_then_released(
  cast cast: State,
  fired fired: Bool,
  own own: List(proc_event.Event),
  caster caster: Caster,
  now_ms now_ms: Int,
  step step: fn() -> #(State, List(Effect)),
) -> #(State, List(Effect)) {
  let followed = fn(taken) {
    released(taken:, caster:, now_ms:) |> continued(caster:, now_ms:)
  }
  case fired {
    False -> settled(cast:, fired:, own:, step: fn() { followed(step()) })
    True -> {
      let #(after, effects) = settled(cast:, fired:, own:, step:)
      let #(next, all) = followed(#(after, effects))
      let #(next, started) =
        settled(cast: after, fired: False, own: [], step: fn() {
          #(next, list.drop(all, list.length(effects)))
        })
      #(next, list.append(effects, started))
    }
  }
}

/// The state with the events the facts raise appended to the pending ones, in the facts'
/// order. A class resource that changed at all raises `ResourceCrosses`, and a fall of the
/// Stalker's suit power also `SuitPowerDrops`; a fall of Focus raises `FocusDrops` and a
/// rise of it nothing, and no `ResourceCrosses`, since no gate of a kind 87 row names the
/// Focus vital. The proc's own holder gate then decides whether the value is the one it
/// waits for, on the holder as it is after the change (`procs_fire`). Three readings are
/// guesses: the change of any class slot is an event of kind 87, a fall of Focus is an
/// event of kind 152, and the gate is not asked whether the value was on the other side
/// before, so a change that stays inside or goes on past the gated range raises the event
/// too (no client code reads a Proc row, `Spell4Effects.effectType.14.dataBits00.152`).
pub fn raised(cast cast: State, facts facts: List(Fact)) -> State {
  let events =
    list.flat_map(facts, fn(fact) {
      case fact {
        StartedMoving -> [
          proc_event.Event(
            trigger: spell_plan.StartsMoving,
            other_unit: None,
            spell: None,
            holder: None,
          ),
        ]
        ResourceMoved(slot:, from:, to:, fired: False) if from != to ->
          list.map(resource_triggers(slot:, fell: to <. from), fn(trigger) {
            proc_event.Event(
              trigger:,
              other_unit: None,
              spell: None,
              holder: None,
            )
          })
        ResourceMoved(..) -> []
      }
    })
  State(..cast, pending: list.append(cast.pending, events))
}

/// The triggers a resource's change raises: Focus raises one on a fall alone, a class slot
/// `ResourceCrosses` and, for the suit power, `SuitPowerDrops` on a fall.
fn resource_triggers(
  slot slot: Int,
  fell fell: Bool,
) -> List(spell_plan.Trigger) {
  use <- bool.guard(slot == class_resource.focus_slot, case fell {
    True -> [spell_plan.FocusDrops]
    False -> []
  })
  case slot == cast_state.suit_power_slot && fell {
    True -> [spell_plan.ResourceCrosses, spell_plan.SuitPowerDrops]
    False -> [spell_plan.ResourceCrosses]
  }
}

/// A creature's ledger replaced casts of this caster (`strike_tell.Pushed`): the node each named
/// cast holds on the creature of that life ends with 0x811, and the crowd-control states the node
/// held end with it (`cast_control.creature_controls_ended`), as a push off by the caster's own
/// stack did, through the removal `cast_proc.pushed_off_removed` that push shares. A cast with no
/// node on the unit yet changes nothing here: the strike rule filed the push in its open round
/// first (genesis_prime/unit/spell/strike `pushed_off`), so the node is never made, and the
/// creature ended the states of the cast when it replaced it, so no `ControlsEnd` is told for a
/// node that was never made (for a made node the creature finds its states ended and changes
/// nothing). A cast the
/// caster no longer holds, one with a node of another life and a second push of one cast change
/// nothing.
pub fn pushed_off(
  cast cast: State,
  now now: Now,
  pushed pushed: strike_tell.Pushed,
) -> #(State, List(Effect)) {
  let holds = cast_state.holds_on(cast:, unit_id: pushed.unit_id)
  let removals =
    list.filter_map(pushed.cast_ids, fn(cast_id) {
      list.find(holds, fn(hold) {
        hold.cast_id == cast_id
        && hold.node.struck == Some(lasting.StruckCreature(life: pushed.life))
      })
      |> result.map(fn(hold) {
        lasting.NodeOff(cast_id: hold.cast_id, unit_id: pushed.unit_id)
      })
    })
  cast_proc.pushed_off_removed(
    cast:,
    holds:,
    removals:,
    now_ms: now.monotonic_ms,
  )
}

/// The events of a blow on the ally `unit_id`, told by its connection, appended to the pending
/// ones as events of that ally.
pub fn ally_events_raised(
  cast cast: State,
  unit_id unit_id: Int,
  events events: List(proc_event.Event),
) -> State {
  State(
    ..cast,
    pending: list.append(
      cast.pending,
      list.map(events, fn(event) {
        proc_event.Event(..event, holder: Some(unit_id))
      }),
    ),
  )
}

/// The held procs fire for the pending events, in the order they happened; within an event,
/// in source order, the cast id and then the effect id, which is row order for one holder. The
/// events are cleared. A proc whose node the input took off is not held, and one the input
/// applied is. `draws` are the 32-bit words and `rolls` the gate rolls drawn for
/// `cast_proc.proc_draws_needed`, taken in the order the procs are matched; `poses`, `indexes` and
/// `units` are those of `cast_proc.pending_units` as `went` takes them, which an event gate against the
/// event's unit reads. A fire's own go is an input of its own, so it raises its own events then
/// and no event raised here is matched in this pass.
pub fn procs_fire(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  poses poses: Dict(Int, area.Pose),
  indexes indexes: Dict(Int, Int),
  units units: Dict(Int, prerequisite.FirstUnit),
  draws draws: List(Int),
  rolls rolls: List(Int),
) -> #(State, List(Effect)) {
  let events = cast.pending
  let cast = State(..cast, pending: [])
  let ordered =
    dict.to_list(cast.procs)
    |> list.sort(fn(first, second) {
      int.compare({ first.0 }.source.cast_id, { second.0 }.source.cast_id)
      |> order.break_tie(int.compare(
        { first.0 }.source.effect_id.value,
        { second.0 }.source.effect_id.value,
      ))
    })
  let #(cast, effects, _, _) =
    list.fold(events, #(cast, [], draws, rolls), fn(so_far, event) {
      let #(cast, effects, draws, rolls) = so_far
      list.filter(ordered, fn(entry) {
        cast_proc.fires_for(hold: entry.0, held: entry.1, event:)
      })
      |> list.fold(#(cast, effects, draws, rolls), fn(so_far, entry) {
        let #(cast, effects, draws, rolls) = so_far
        let hold = entry.0
        let row = { entry.1 }.row
        let #(words, roll_count) = proc.draws_needed(row:)
        let #(taken, draws) = list.split(draws, words)
        let #(own_rolls, rolls) = list.split(rolls, roll_count)
        let #(cast, more) = case dict.get(cast.procs, hold) {
          Error(Nil) -> #(cast, [])
          Ok(held) ->
            proc_matched(
              cast:,
              caster:,
              now_ms: now.monotonic_ms,
              event:,
              hold:,
              held:,
              draw: option.from_result(list.first(taken)),
              rolls: own_rolls,
              poses:,
              indexes:,
              units:,
            )
        }
        #(cast, list.append(effects, more), draws, rolls)
      })
    })
  #(cast, effects)
}

/// One held proc against one event of its trigger: what `proc.decide` gives, carried out. The
/// holder's subject is the caster as `cast_tick.subject_of` has it, and the event's the struck unit as
/// a Proxy's target gate reads it (`cast_tick.struck_subject`), or the caster again for an event with
/// no other unit. The spell of the cast that holds the proc is the caster's own cast's, or, for an
/// entry held on an ally, the spell of the change held on that ally (`holder_spell`).
fn proc_matched(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  event event: proc_event.Event,
  hold hold: ProcHold,
  held held: HeldProc,
  draw draw: Option(Int),
  rolls rolls: List(Int),
  poses poses: Dict(Int, area.Pose),
  indexes indexes: Dict(Int, Int),
  units units: Dict(Int, prerequisite.FirstUnit),
) -> #(State, List(Effect)) {
  let row = held.row
  case holder_spell(cast:, hold:) {
    Error(Nil) -> #(cast, [
      Log(
        level: LogWarning,
        text: "the Proc effect "
          <> int.to_string(row.effect_id.value)
          <> " is held by the cast "
          <> int.to_string(hold.source.cast_id)
          <> case hold.holder {
          None -> ", which is neither live nor lingering"
          Some(unit_id) ->
            " on the unit "
            <> int.to_string(unit_id)
            <> ", which holds no change on it"
        }
          <> ", so it does not fire",
      ),
    ])
    Ok(#(holder_spell4_id, handed_down)) -> {
      let holder_subject = cast_tick.subject_of(cast:, caster:)
      let event_subject = case event.other_unit {
        Some(unit) ->
          cast_tick.struck_subject(
            cast:,
            caster:,
            primary_target: unit,
            poses:,
            indexes:,
            units:,
          )
        None -> holder_subject
      }
      case
        proc.decide(
          row:,
          fires_ms: held.fires_ms,
          now_ms:,
          event:,
          holder_unit: option.unwrap(hold.holder, caster.unit_id),
          holder_subject:,
          event_subject:,
          draw:,
          rolls:,
        )
      {
        proc.Fires(at:, delay_ms:) ->
          proc_fires(
            cast:,
            caster:,
            now_ms:,
            hold:,
            held:,
            holder_spell4_id:,
            handed_down:,
            at:,
            delay_ms:,
            poses:,
          )
        proc.CannotTell(why:) -> #(cast, [Log(level: LogDebug, text: why)])
        proc.OutOfLimit
        | proc.FilteredOut
        | proc.HolderGateFails
        | proc.EventGateFails
        | proc.MissedChance -> #(cast, [])
      }
    }
  }
}

/// The spell of the cast that holds the proc `hold` names, with the item whose value its
/// children read: the caster's own entry takes both from the cast, live or lingering
/// (`Holder.handed_down`), and an entry held on an ally takes the spell from the change held on
/// that ally, which stays when the cast has lost its last node on the ally (a spell with
/// propertyFlags 0x100), and no item: an entry is held on an ally only for a Proc row aimed at
/// the primary target or the area allies, which no item's cast holds in the client's tables
/// (`cast.gaps`).
fn holder_spell(
  cast cast: State,
  hold hold: ProcHold,
) -> Result(#(Spell4Id, Option(PressedFrom)), Nil) {
  case hold.holder {
    Some(unit_id) ->
      cast_state.held_spell_on_player(cast:, source: hold.source, unit_id:)
      |> result.map(fn(spell4_id) { #(spell4_id, None) })
    None ->
      result.map(
        cast_state.holder_of(cast:, cast_id: hold.source.cast_id),
        fn(holder) { #(holder.spell.spell4_id, holder.handed_down) },
      )
  }
}

/// A proc that fires: refused for a caster of a life its spell's caster condition does not
/// allow (`Spell4.spell4ConditionsIdCaster`, `cast.dead_player`), which writes a debug line
/// and records no fire; refused when it is held on an ally and aimed at the creature that
/// struck the ally, which the caster's picture does not show, since the caster has no place
/// for it and the cast would hit nothing; else recorded as a fire at the event on the entry
/// that fired, and its spell cast at `at` at once or, with a delay, when `ProcDue` runs out. The
/// cast starts as a child of the holder's spell does: the holder's spell is its root and
/// parent, no 0x7fd. A fire at the ally the entry is held on names that ally as the child's
/// player, and one aimed at its holder, the caster, names the caster (`holder_named`).
fn proc_fires(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  hold hold: ProcHold,
  held held: HeldProc,
  holder_spell4_id holder_spell4_id: Spell4Id,
  handed_down handed_down: Option(PressedFrom),
  at at: Int,
  delay_ms delay_ms: Int,
  poses poses: Dict(Int, area.Pose),
) -> #(State, List(Effect)) {
  let row = held.row
  let striker_unseen = case hold.holder {
    Some(ally) -> at != ally && !dict.has_key(poses, at)
    None -> False
  }
  case cast_proc.proc_refusal(caster:, row:, holder_spell4_id:) {
    Some(refusal) -> #(cast, [refusal])
    None if striker_unseen -> #(cast, [
      Log(
        level: LogDebug,
        text: "the Proc effect "
          <> int.to_string(row.effect_id.value)
          <> " is aimed at the unit "
          <> int.to_string(at)
          <> ", which is not in the caster's sight, so it does not fire",
      ),
    ])
    None -> {
      let cast =
        State(
          ..cast,
          procs: dict.insert(
            cast.procs,
            hold,
            HeldProc(row:, fires_ms: [
              now_ms,
              ..proc.counted(limit: row.limit, fires_ms: held.fires_ms, now_ms:)
            ]),
          ),
        )
      case delay_ms {
        0 ->
          proc_started(
            cast:,
            caster:,
            now_ms:,
            row:,
            holder_spell4_id:,
            from: handed_down,
            at:,
            named_player: case hold.holder {
              Some(ally) if ally == at -> Some(ally)
              Some(_) | None -> holder_named(row:, caster:, at:)
            },
          )
        _ -> {
          let #(cast, _, start) =
            cast_state.armed(
              cast:,
              due: ProcDue(source: hold.source, row:, at:),
              after_ms: delay_ms,
            )
          #(cast, [start])
        }
      }
    }
  }
}

/// The player the cast of a proc's spell at `at` names: the caster when the proc is aimed at
/// its holder and that is the caster, who is then the cast's target. A proc aimed at another
/// unit and cast at the caster for want of one borrows it as a stand-in, so it names none.
fn holder_named(
  row row: spell_plan.ProcRow,
  caster caster: Caster,
  at at: Int,
) -> Option(Int) {
  case row.aim == spell_plan.AtHolder && at == caster.unit_id {
    True -> Some(at)
    False -> None
  }
}

/// The cast of a proc's spell at the unit `at`, started as a child of the holder's spell.
fn proc_started(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  row row: spell_plan.ProcRow,
  holder_spell4_id holder_spell4_id: Spell4Id,
  from from: Option(PressedFrom),
  at at: Int,
  named_player named_player: Option(Int),
) -> #(State, List(Effect)) {
  child_started(
    cast:,
    caster:,
    now_ms:,
    spell: row.spell,
    root: holder_spell4_id,
    parent: holder_spell4_id,
    primary_target: at,
    named_player:,
    named_creature: None,
    counted_with: WithNothing,
    from:,
    fired: True,
    // A guess of this project: nothing read says where a placed cast's proc casts.
    placed: None,
  )
}

/// A cast of `spell` starts as a child: a Proxy's child, a proc's spell and a periodic Proxy's
/// tick all start the same way. `parent` is the spell whose row started it, which need not be
/// live, and `root` the spell the client's 0x7ff names as the root; no threshold is touched,
/// and a global cooldown starts only when the child's spell has one (`start`). `counted_with`
/// and `from` are what the child counts its quest rows with and the item whose value it
/// reads, handed down from the cast that started it (`WithNothing` for a proc and a tick,
/// which count no quest row). `fired` is true for the cast a proc fire starts and for every
/// child below a fired cast (`Child.fired`). `named_player` is the player the child is truly
/// started on, the caster included (`Live.named_player`): another player the caster no longer sees
/// starts no child, and a debug line says so, as the press's own rule refuses a press at a
/// player out of sight. `named_creature` is the creature such a child is started on; the
/// picture of creatures is the connection's, so no sight check is made here.
fn child_started(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  spell spell: Spell,
  root root: Spell4Id,
  parent parent: Spell4Id,
  primary_target primary_target: Int,
  named_player named_player: Option(Int),
  named_creature named_creature: Option(Int),
  counted_with counted_with: AdvanceWith,
  from from: Option(PressedFrom),
  fired fired: Bool,
  placed placed: Option(Place),
) -> #(State, List(Effect)) {
  let unseen =
    option.then(named_player, fn(player) {
      // The caster always sees itself.
      case
        player == caster.unit_id
        || dict.has_key(caster.players_in_sight, player)
      {
        True -> None
        False -> Some(player)
      }
    })
  case unseen {
    Some(player) -> #(cast, [
      Log(
        level: LogDebug,
        text: "the child cast of Spell4 "
          <> int.to_string(spell.spell4_id.value)
          <> " is not started on unit "
          <> int.to_string(player)
          <> ": it is not in the caster's sight",
      ),
    ])
    None ->
      start(
        cast:,
        caster:,
        now_ms:,
        spell:,
        root:,
        parent: Some(parent),
        primary_target:,
        client_cast_id: None,
        role: Child(
          counted_with:,
          from:,
          named_player:,
          named_creature:,
          fired:,
        ),
        spent: None,
        reserved: [],
        spending: None,
        placed:,
      )
  }
}

/// A fire's delay ran out: its spell is cast, unless its holder's cast has ended since or the
/// caster's life is one the spell refuses now.
fn proc_due(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  source source: unit_properties.Source,
  row row: spell_plan.ProcRow,
  at at: Int,
) -> #(State, List(Effect)) {
  case cast_state.holder_of(cast:, cast_id: source.cast_id) {
    Error(Nil) -> #(cast, [])
    Ok(holder) ->
      case
        cast_proc.proc_refusal(
          caster:,
          row:,
          holder_spell4_id: holder.spell.spell4_id,
        )
      {
        Some(refusal) -> #(cast, [refusal])
        None ->
          proc_started(
            cast:,
            caster:,
            now_ms:,
            row:,
            holder_spell4_id: holder.spell.spell4_id,
            from: holder.handed_down,
            at:,
            named_player: holder_named(row:, caster:, at:),
          )
      }
  }
}

/// A step's result with the held press started when the step cleared the current
/// cast it waited for.
fn released(
  taken taken: #(State, List(Effect)),
  caster caster: Caster,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, effects) = taken
  let caster = cast_cost.after_payments(caster:, effects:)
  case cast.held {
    Some(Held(origin:, resolution:, until: CastClears)) ->
      case cast.current {
        None -> {
          let #(cast, started) =
            press_of(
              cast: State(..cast, held: None),
              caster:,
              now_ms:,
              origin:,
              resolution:,
            )
          #(cast, list.append(effects, started))
        }
        Some(_) -> taken
      }
    Some(Held(until: CooldownEnds, ..)) | None -> taken
  }
}

fn pressed(
  cast cast: State,
  press press: cast_ability.CastAbility,
  caster caster: Caster,
  plans plans: Plans,
  target_of target_of: fn(Int) -> activate.Target,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  use <- bool.guard(
    when: press.client_cast_id == 0,
    return: Error(NoClientCastId),
  )
  use <- bool.guard(
    when: press.press == 0,
    return: Ok(
      #(cast, [
        Log(
          level: LogInfo,
          text: "a press with the press bit 0 is a console setting's, which is not built",
        ),
      ]),
    ),
  )
  case
    bag_resolution(
      cast:,
      caster:,
      plans:,
      client_cast_id: press.client_cast_id,
      bag_index: press.bag_index,
    )
  {
    Error(refused) -> Ok(#(cast, [refused]))
    Ok(resolution) ->
      Ok(pressed_at(
        cast:,
        caster:,
        now_ms: now.monotonic_ms,
        origin: ClientCast(client_cast_id: press.client_cast_id),
        named: press.target_unit_id,
        target_of:,
        resolution:,
      ))
  }
}

/// What the client's press of a bag slot casts, or the refusal written when the slot holds
/// no ability or its open threshold has no stage left.
fn bag_resolution(
  cast cast: State,
  caster caster: Caster,
  plans plans: Plans,
  client_cast_id client_cast_id: Int,
  bag_index bag_index: Int,
) -> Result(Resolution, Effect) {
  case cast_press.ability_at(caster:, plans:, bag_index:) {
    Error(Nil) ->
      Error(cast_frame.refused_unknown(client_cast_id:, spell4_id: 0))
    Ok(plain) -> {
      let ability = cast_press.surged(cast:, caster:, ability: plain)
      cast_press.resolved(cast:, caster:, bag_spell: plain.spell4_id, ability:)
      |> result.replace_error(cast_frame.refused_unknown(
        client_cast_id:,
        spell4_id: ability.spell4_id.value,
      ))
    }
  }
}

/// Where a cast is: the point it was placed at, else the caster's place now.
fn place_of(placed placed: Option(Place), caster caster: Caster) -> Place {
  option.unwrap(placed, caster.place)
}

/// The caster's 0x9b, a press that placed its spell on the ground (`opcode.0x9b`). Only a
/// spell of the Ground kind is placed, and only at a point of three finite numbers; any
/// other is refused unknown (4). The cast is on the caster, a guess of this project: the
/// message names no unit.
fn pressed_at_point(
  cast cast: State,
  press press: cast_ability_at_point.CastAbilityAtPoint,
  caster caster: Caster,
  plans plans: Plans,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  use <- bool.guard(
    when: press.client_cast_id == 0,
    return: Error(NoClientCastId),
  )
  case
    bag_resolution(
      cast:,
      caster:,
      plans:,
      client_cast_id: press.client_cast_id,
      bag_index: press.bag_index,
    )
  {
    Error(refused) -> Ok(#(cast, [refused]))
    Ok(resolution) -> {
      let point = placed_point(x: press.x, y: press.y, z: press.z)
      case resolution.ability.targeting.kind, point {
        target_mechanic.Ground, Ok(point) ->
          Ok(press_of(
            cast:,
            caster:,
            now_ms: now.monotonic_ms,
            origin: ClientCast(client_cast_id: press.client_cast_id),
            resolution: Resolution(..resolution, point: Some(point)),
          ))
        target_mechanic.Ground, Error(Nil)
        | target_mechanic.Caster, _
        | target_mechanic.Targeted, _
        | target_mechanic.Unread(..), _
        ->
          Ok(
            #(cast, [
              cast_frame.refused_unknown(
                client_cast_id: press.client_cast_id,
                spell4_id: resolution.ability.spell4_id.value,
              ),
            ]),
          )
      }
    }
  }
}

/// The point a press placed, from the bits of its three floats, or `Error(Nil)` when one
/// is no finite number.
fn placed_point(
  x x: Int,
  y y: Int,
  z z: Int,
) -> Result(cast_state.PlacedPoint, Nil) {
  let coordinate = fn(bits) {
    float32.bits(number: bits) |> result.try(float32.value)
  }
  use x <- result.try(coordinate(x))
  use y <- result.try(coordinate(y))
  use z <- result.map(coordinate(z))
  cast_state.PlacedPoint(x:, y:, z:)
}

/// A resolved press at the unit it names: the press at the unit's judged target, or the
/// refusal of the client's own target check (`press_target.judge`). A client's 0x9a and the
/// auto attack's 0xE3 both end here, so they refuse the same.
fn pressed_at(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  origin origin: PressOrigin,
  named named: Int,
  target_of target_of: fn(Int) -> activate.Target,
  resolution resolution: Resolution,
) -> #(State, List(Effect)) {
  case
    cast_press.at_a_unit(
      spell: resolution.ability,
      named:,
      caster_unit_id: caster.unit_id,
      target_of:,
    )
  {
    Ok(primary_target) ->
      press_of(
        cast:,
        caster:,
        now_ms:,
        origin:,
        resolution: Resolution(..resolution, primary_target:),
      )
    Error(refusal) ->
      refused_press(
        cast:,
        origin:,
        spell: resolution.ability,
        ability: resolution.ability,
        refusal:,
        release_at: release_at(resolution:, now_ms:),
      )
  }
}

/// The client's click on the auto attack (0xE3, `opcode.0xe3`): one cast of the class's
/// attack at the target the client last set, which the client's chooser (`0x140397740`)
/// names (`Caster.attack`) and its press judges as a press at that unit (`0x1403ae8c0`). The
/// client sends no release and no repeat, so the bit is not read, and no cast id, so the
/// press is made as a held key's is: the server mints the cast id, no 0x7fd is written and
/// a refusal carries the client cast id 0. It starts no hold. A class the tables hold no
/// attacks of is refused as an unknown spell; an attack the server cannot plan is refused
/// as any unbuilt spell is (`press.not_built_refused`).
fn default_attack(
  cast cast: State,
  caster caster: Caster,
  plans plans: Plans,
  target_of target_of: fn(Int) -> activate.Target,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case caster.attack {
    None -> #(cast, [
      cast_frame.refused_unknown(client_cast_id: 0, spell4_id: 0),
    ])
    Some(class_attack.Attack(spell4_id:, plan: Error(why))) ->
      cast_press.not_built_refused(
        cast:,
        client_cast_id: 0,
        spell4_id: spell4_id.value,
        key: UnbuiltSpell(spell4_id.value),
        result: cast_result.IllegalSpellCast,
        what: "the auto-attack spell with Spell4 ",
        why: "is not built: " <> spell_plan.describe(error: why),
      )
    Some(class_attack.Attack(spell4_id:, plan: Ok(planned))) -> {
      let #(spell, logs) =
        cast_press.with_held_children(spell: planned, caster:, plans:)
      case
        cast_press.resolved(
          cast:,
          caster:,
          bag_spell: spell.spell4_id,
          ability: spell,
        )
      {
        Error(Nil) -> #(cast, [
          cast_frame.refused_unknown(
            client_cast_id: 0,
            spell4_id: spell4_id.value,
          ),
        ])
        Ok(resolution) ->
          pressed_at(
            cast:,
            caster:,
            now_ms:,
            origin: AutoAttack,
            named: option.unwrap(caster.held_target, 0),
            target_of:,
            resolution: Resolution(
              ..resolution,
              logs: list.append(logs, resolution.logs),
            ),
          )
      }
    }
  }
}

/// The key of an ability goes down (held 1) or up (held 0). The client's reader
/// refuses a body longer or shorter than the message (`opcode.0x4db`), which ends
/// the connection, and a bag index with no ability is answered as a 0x9a's is,
/// with the client cast id 0 the client shows with no pending cast
/// (`cast.hold_stop`).
fn key_held(
  cast cast: State,
  change change: ability_hold.AbilityHold,
  caster caster: Caster,
  plans plans: Plans,
  target_of target_of: fn(Int) -> activate.Target,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let now_ms = now.monotonic_ms
  Ok(
    case
      cast_press.ability_at(caster:, plans:, bag_index: change.bag_index),
      change.held == 1
    {
      Error(Nil), True -> #(cast, [
        cast_frame.refused_unknown(client_cast_id: 0, spell4_id: 0),
      ])
      Error(Nil), False -> #(cast, [
        Log(
          level: LogDebug,
          text: "the key of the bag index "
            <> int.to_string(change.bag_index)
            <> ", which holds no ability, comes up",
        ),
      ])
      Ok(ability), True ->
        key_down_at(
          cast:,
          caster:,
          ability:,
          named: change.target_unit_id,
          target_of:,
        )
      Ok(ability), False -> key_up(cast:, caster:, ability:, now_ms:)
    },
  )
}

/// The ability's key goes down at the unit the message names: the hold starts with the
/// primary target the spell's targeting kind makes of it, which each repeat presses at,
/// or the key is refused with the client cast id 0 and no hold starts.
fn key_down_at(
  cast cast: State,
  caster caster: Caster,
  ability ability: Spell,
  named named: Int,
  target_of target_of: fn(Int) -> activate.Target,
) -> #(State, List(Effect)) {
  let swapped = cast_press.surged(cast:, caster:, ability:)
  case
    cast_press.at_a_unit(
      spell: swapped,
      named:,
      caster_unit_id: caster.unit_id,
      target_of:,
    )
  {
    Ok(target) -> cast_press.key_down(cast:, ability:, target:)
    Error(refusal) ->
      refused_press(
        cast:,
        origin: HeldKey,
        spell: swapped,
        ability:,
        refusal:,
        release_at: None,
      )
  }
}

/// The ability's key comes up: its repeats stop, and the cast under way is left to
/// end. A ChargeRelease ability with its threshold open fires its charged stage, as
/// a 0x9a release does: the bag ability is swapped as a press swaps it, and the open
/// threshold is found by the swapped spell as a press finds it.
fn key_up(
  cast cast: State,
  caster caster: Caster,
  ability plain: Spell,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, cancels) = case cast.holding {
    Some(Holding(ability: held, ..))
      if held.spell4_base_id == plain.spell4_base_id
    -> cast_press.stop_holding(cast:)
    Some(_) | None -> #(cast, [])
  }
  let ability = cast_press.surged(cast:, caster:, ability: plain)
  case cast_press.threshold_of(cast:, ability:) {
    Ok(Threshold(ability: charging, ..))
      if charging.method == spell_plan.ChargeRelease
    ->
      case
        cast_press.resolved(
          cast:,
          caster:,
          bag_spell: plain.spell4_id,
          ability:,
        )
      {
        Error(Nil) -> #(cast, [
          cast_frame.refused_unknown(
            client_cast_id: 0,
            spell4_id: charging.spell4_id.value,
          ),
          ..cancels
        ])
        Ok(resolution) -> {
          let #(cast, released) =
            press_of(cast:, caster:, now_ms:, origin: HeldKey, resolution:)
          #(cast, list.append(cancels, released))
        }
      }
    Ok(_) | Error(Nil) -> #(cast, cancels)
  }
}

/// A step's result with the held ability cast again when the step left nothing in
/// its way: its last cast is over, the caster's current cast is, and no timer waits
/// for a cooldown (`cast.hold_repeat`).
fn continued(
  taken taken: #(State, List(Effect)),
  caster caster: Caster,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, effects) = taken
  let caster = cast_cost.after_payments(caster:, effects:)
  case cast.holding {
    Some(Holding(ability:, target:, repeat_timer: None, last_cast:, ..)) -> {
      let #(cast, more) =
        repeated(cast:, caster:, now_ms:, ability:, target:, last_cast:)
      #(cast, list.append(effects, more))
    }
    Some(Holding(repeat_timer: Some(_), ..)) | None -> taken
  }
}

/// The held ability's next cast: a refusal when no stage is left, nothing while its
/// last cast or the caster's current cast is under way, a timer while a cooldown
/// runs, else the press itself.
fn repeated(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  ability plain: Spell,
  target target: PressTarget,
  last_cast last_cast: Option(Int),
) -> #(State, List(Effect)) {
  let ability = cast_press.surged(cast:, caster:, ability: plain)
  case
    cast_press.resolved(cast:, caster:, bag_spell: plain.spell4_id, ability:)
  {
    Error(Nil) -> cast_press.no_stage_left(cast:, ability:)
    Ok(resolution) ->
      next_cast(
        cast:,
        caster:,
        now_ms:,
        resolution: Resolution(..resolution, primary_target: target),
        last_cast:,
      )
  }
}

fn next_cast(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  resolution resolution: Resolution,
  last_cast last_cast: Option(Int),
) -> #(State, List(Effect)) {
  let last_cast_is_live =
    option.map(last_cast, dict.has_key(cast.casts, _)) == Some(True)
  let blocked =
    last_cast_is_live
    || cast_cost.casting(cast)
    && !resolution.spell.ignores_casting
    || option.is_some(cast.held)
  let wait_ms = case last_cast {
    Some(_) ->
      cast_press.cooldown_wait_ms(cast:, spell: resolution.spell, now_ms:)
    None -> 0
  }
  case blocked, wait_ms > 0 {
    True, _ -> #(cast, [])
    False, True -> repeat_after(cast:, wait_ms:)
    False, False ->
      press_of(cast:, caster:, now_ms:, origin: HeldKey, resolution:)
  }
}

/// The held ability waits `wait_ms` for its cooldowns on a timer of its own.
fn repeat_after(
  cast cast: State,
  wait_ms wait_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, timer, start) =
    cast_state.armed(cast:, due: RepeatHeld, after_ms: wait_ms)
  #(
    State(
      ..cast,
      holding: option.map(cast.holding, fn(holding) {
        Holding(..holding, repeat_timer: Some(timer))
      }),
    ),
    [start],
  )
}

/// What a press of a spell comes to: the client's refusal, a held press or a
/// cast that starts. A press with no client cast id is a held key's (0x4DB) or the
/// auto attack's (0xE3) (`PressOrigin`): the server mints the cast id, no 0x7fd is written,
/// a refusal carries the client cast id 0, and a cooldown or a current cast is waited for by
/// the hold itself, or for the auto attack by one queued press.
fn press_of(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  origin origin: PressOrigin,
  resolution resolution: Resolution,
) -> #(State, List(Effect)) {
  let #(cast, effects) =
    press_resolved(
      cast:,
      caster:,
      now_ms:,
      origin:,
      resolution: Resolution(..resolution, logs: []),
    )
  #(cast, list.append(resolution.logs, effects))
}

/// A resolved press: the 91 refusal of a press at a player the caster no longer has in
/// sight, the 285 refusal of a spell with no threshold time that no Proxy replaced (the
/// client tests the resolved spell, `0x1403c0144`, fact `cast.proxy_press`), the faction
/// test of a press at a player (`press_target.faction_precheck`, which the client runs
/// before the caster's checks), the verdict on the spell, and, when the caster's checks pass
/// or queue the press, the rest of the target's checks (`press_target.judge` for a player,
/// `cast_press.creature_refusal` for a creature, as the press saw it). Every start
/// of a bag cast passes here, so a repeat, a queued press and a press released from a wait
/// are judged by the players in sight of the input that starts them, and by the creature as
/// the press that named it saw it. A Proxy of such a press is cast as the press itself (`Base` of
/// the Proxy's spell), so a Proxy with a threshold of its own opens it.
fn press_resolved(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  origin origin: PressOrigin,
  resolution resolution: Resolution,
) -> #(State, List(Effect)) {
  let spell = resolution.spell
  let is_release = cast_press.is_release(resolution:)
  let held = option.is_some(cast.held)
  let closes_at = release_at(resolution:, now_ms:)
  let refusal = fn(result) {
    cast_frame.refused(
      client_cast_id: cast_state.refusal_cast_id(origin:),
      spell4_id: spell.spell4_id.value,
      result:,
    )
  }
  let target_state = case resolution.primary_target {
    OnPlayer(unit_id:) ->
      case dict.has_key(caster.players_in_sight, unit_id) {
        True -> dict.get(caster.other_players, unit_id) |> option.from_result
        False -> None
      }
    _ -> None
  }
  let target_unseen = case resolution.primary_target {
    OnPlayer(..) -> option.is_none(target_state)
    OnCaster | OnNamedCreature(..) -> False
  }
  let creature_seen = case resolution.primary_target {
    OnNamedCreature(seen:, ..) -> Some(seen)
    _ -> None
  }
  // The press of an ability that uses charges and holds none is refused before the target
  // is picked and the cooldowns are read (`CastAbilityBagSpell` 0x14039a040); a stage of
  // a held press is the press that already spent its charge.
  let charges = case resolution.stage {
    None -> caster.charges_of(resolution.ability.spell4_base_id)
    Some(_) -> None
  }
  let judged = case
    ability_charges.pressable(
      book: cast.charges,
      base: resolution.ability.spell4_base_id,
      charges:,
    ),
    target_unseen,
    resolution.stage == None
    && spell_plan.lacks_threshold_time(
      method: spell.method,
      threshold_ms: spell.threshold_ms,
    )
  {
    False, _, _ -> Refuse(result: cast_result.SpellNoCharges)
    True, True, _ -> Refuse(result: cast_result.NoTarget)
    True, False, True -> Refuse(result: cast_result.IllegalSpellCast)
    True, False, False ->
      cast_press.verdict_at(
        cast:,
        caster:,
        spell:,
        now_ms:,
        is_release:,
        target: target_state,
        creature: creature_seen,
        point: resolution.point,
      )
  }
  let primary_target = case resolution.primary_target {
    OnCaster -> caster.unit_id
    OnPlayer(unit_id:) | OnNamedCreature(unit_id:, ..) -> unit_id
  }
  case judged {
    Accept(paid:) -> {
      let payments = paid.payments
      let cast = case origin {
        ClientCast(..) | AutoAttack -> cast
        HeldKey ->
          cast_press.hold_started(
            cast:,
            ability: resolution.ability,
            cast_id: cast_state.next_cast_id(cast:, caster:),
          )
      }
      let spending =
        option.map(charges, fn(charges) {
          #(resolution.ability.spell4_base_id, charges)
        })
      let #(taken, reserved) = case cast_cost.pays_at_accept(spell:) {
        True -> #(cast_cost.paying(payments:), [])
        False -> #([], payments)
      }
      let placed =
        option.map(resolution.point, press_target.placed_at(caster:, point: _))
      let #(cast, started) = case resolution.stage {
        None ->
          start(
            cast:,
            caster:,
            now_ms:,
            spell:,
            root: resolution.ability.spell4_id,
            parent: None,
            primary_target:,
            client_cast_id: cast_state.client_cast_id_of(origin:),
            role: Base(
              ability: case resolution.proxied {
                True -> spell
                False -> resolution.ability
              },
              bag_spell: resolution.bag_spell,
            ),
            spent: paid.spent,
            reserved:,
            spending:,
            placed:,
          )
        Some(index) ->
          start(
            cast:,
            caster:,
            now_ms:,
            spell:,
            root: resolution.ability.spell4_id,
            parent: Some(resolution.ability.spell4_id),
            primary_target:,
            client_cast_id: cast_state.client_cast_id_of(origin:),
            role: Stage(ability: resolution.ability, index:),
            spent: paid.spent,
            reserved:,
            spending:,
            placed:,
          )
      }
      #(cast, list.append(taken, started))
    }
    Refuse(result:) ->
      case waiting_to_stand(cast:, origin:, result:, now_ms:) {
        Ok(waiting) -> waiting
        Error(Nil) ->
          refused_press(
            cast:,
            origin:,
            spell:,
            ability: resolution.ability,
            refusal: PressRefused(result:),
            release_at: closes_at,
          )
      }
    NotBuilt(result:, why:) ->
      refused_press(
        cast:,
        origin:,
        spell:,
        ability: resolution.ability,
        refusal: PressNotBuilt(result:, why:),
        release_at: closes_at,
      )
    Hold(..) | HoldForCast if is_release && held -> #(cast, [
      refusal(cast_result.SpellAlreadyCasting),
    ])
    Hold(wait_ms:) ->
      case origin, is_release {
        HeldKey, False -> repeat_after(cast:, wait_ms:)
        ClientCast(..), _ | AutoAttack, _ | HeldKey, True -> {
          let #(cast, _, start) =
            cast_state.armed(cast:, due: StartHeld, after_ms: wait_ms)
          #(
            State(
              ..cast,
              held: Some(Held(origin:, resolution:, until: CooldownEnds)),
            ),
            [start],
          )
        }
      }
    HoldForCast ->
      case origin, is_release {
        HeldKey, False -> #(cast, [])
        ClientCast(..), _ | AutoAttack, _ | HeldKey, True -> #(
          State(
            ..cast,
            held: Some(Held(origin:, resolution:, until: CastClears)),
          ),
          [],
        )
      }
  }
}

/// A held key's press refused for a moving caster, before its hold has started a cast, waits
/// and asks again instead: the client sends a held key's press without the moves it has
/// waiting (`0x1403bd3d0`; a 0x9a press follows them, `0x1403988d0`), so the server's flag can
/// be one send interval old. `Error(Nil)` for a refusal that stands.
fn waiting_to_stand(
  cast cast: State,
  origin origin: PressOrigin,
  result result: cast_result.CastResult,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Nil) {
  use <- bool.guard(
    when: result != cast_result.CasterCannotBeMoving,
    return: Error(Nil),
  )
  case origin, cast.holding {
    HeldKey, Some(Holding(last_cast: None, standing_due_ms:, ..) as holding) -> {
      let due_ms = option.unwrap(standing_due_ms, now_ms + standing_wait_ms)
      use <- bool.guard(when: now_ms >= due_ms, return: Error(Nil))
      let holding = Holding(..holding, standing_due_ms: Some(due_ms))
      Ok(repeat_after(
        cast: State(..cast, holding: Some(holding)),
        wait_ms: standing_ask_ms,
      ))
    }
    _, _ -> Error(Nil)
  }
}

/// The time a refused press closes its charge at: that of a release of a charge, else none.
fn release_at(
  resolution resolution: Resolution,
  now_ms now_ms: Int,
) -> Option(Int) {
  case cast_press.is_release(resolution:) {
    True -> Some(now_ms)
    False -> None
  }
}

/// A press refused before it starts a cast, written as the client's 0x7fc for the client's
/// cast id (0 for a held key's or the auto attack's) and, for a press the server does not
/// build, logged once for the spell. A refused repeat of a held key ends the hold. A refused
/// release of a charge (`release_at` is its time) closes the charge's threshold after the
/// refusal, unless another release of the charge is held, which closes it itself. The
/// client sends nothing for a refused release, so ending the charge with the server's
/// 0x814 and 0x7fe is this project's own choice.
fn refused_press(
  cast cast: State,
  origin origin: PressOrigin,
  spell spell: Spell,
  ability ability: Spell,
  refusal refusal: PressRefusal,
  release_at release_at: Option(Int),
) -> #(State, List(Effect)) {
  let client_cast_id = cast_state.refusal_cast_id(origin:)
  let #(cast, refused) = case refusal {
    PressRefused(result:) ->
      cast_press.refused_hold(cast:, origin:, ability:, effects: [
        cast_frame.refused(
          client_cast_id:,
          spell4_id: spell.spell4_id.value,
          result:,
        ),
      ])
    PressNotBuilt(result:, why:) -> {
      let #(cast, effects) =
        cast_press.not_built_refused(
          cast:,
          client_cast_id:,
          spell4_id: spell.spell4_id.value,
          key: UnbuiltSpell(spell.spell4_id.value),
          result:,
          what: "the ability with Spell4 ",
          why:,
        )
      cast_press.refused_hold(cast:, origin:, ability:, effects:)
    }
  }
  case release_at {
    Some(now_ms) ->
      case waiting_release_of(cast:, ability:) {
        True -> #(cast, refused)
        False -> {
          let #(cast, closed) = close_threshold(cast:, ability:, now_ms:)
          #(cast, list.append(refused, closed))
        }
      }
    None -> #(cast, refused)
  }
}

/// Whether a release of the ability's charge is held for a cooldown or a cast: it closes
/// the charge when it fires or is refused, so another release's refusal leaves it open.
fn waiting_release_of(cast cast: State, ability ability: Spell) -> Bool {
  case cast.held {
    Some(Held(resolution:, ..)) ->
      cast_press.is_release(resolution:)
      && resolution.ability.spell4_id == ability.spell4_id
    None -> False
  }
}

fn cancelled(
  cast cast: State,
  cancel cancel: CancelCast,
  caster caster: Caster,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  let reason = cast_result.to_value(cancel.reason)
  use <- bool.guard(
    when: !{
      { reason == 6 || reason == 11 }
      && cancel.cancelled == 1
      || reason == 0
      && cancel.cancelled == 0
    },
    return: Error(UnknownCancel(reason:, bit: cancel.cancelled)),
  )
  // A cancel is the player's intent to stop: the cast it names ends the hold that
  // started it (the server's choice), so nothing restarts or fires after it.
  let #(cast, stopped) =
    cast_press.stop_holding_cast(cast:, cast_id: cancel.cast_id)
  let #(cast, effects) =
    cancelling(cast:, cancel:, caster:, now_ms: now.monotonic_ms)
  Ok(#(cast, list.append(stopped, effects)))
}

/// The client's 0x802, a right-click on a buff icon in the beneficial buff bar of the target
/// frame (`opcode.0x802`), whose unit is any the player targets: the player, an ally or a
/// creature. The client sends it only for a spell of class 14 or 36, and for a method 10 cast
/// only when the player is its primary target (`spell_plan.cancelable_by_click`). It ends the
/// player's own node of the named cast and no other (bezgelor's value, a marked guess: the
/// client reads no answer, and the node of the cast on another unit stays). A live channel is
/// ended as a lingering cast is, its node only (a guess). The rule reads only the player's own
/// cast state, so a cast of another caster is not ended, and nor is a cast of the player's
/// whose node the player does not hold, such as its heal over time on an ally (listed gaps).
/// An id that holds no cast or no node of the player's, or a class the client does not send a
/// click for, is dropped with a debug line and the connection goes on (a second click of the
/// same icon arrives after the first ended the node).
fn buff_cancelled(
  cast cast: State,
  cancel cancel: CancelBuff,
  caster caster: Caster,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Refusal) {
  let cast_id = cancel.cast_id
  let dropped = fn(why) {
    Ok(
      #(cast, [
        Log(
          level: LogDebug,
          text: "the client cancelled the buff of the cast "
            <> int.to_string(cast_id)
            <> ", which "
            <> why,
        ),
      ]),
    )
  }
  case cast_state.caster_of(cast_id) == caster.unit_id {
    False -> dropped("is of another caster")
    True ->
      case cast_state.holder_of(cast:, cast_id:) {
        Error(Nil) -> dropped("is not held")
        Ok(holder) ->
          case
            spell_plan.cancelable_by_click(holder.spell.class),
            holder.spell.method,
            dict.has_key(holder.nodes, caster.unit_id)
          {
            False, _, _ ->
              dropped("is of a class the client sends no click for")
            _, spell_plan.OtherMethod(id: 10), _
              if holder.primary_target != caster.unit_id
            -> dropped("is a method 10 cast of another target")
            _, _, False -> dropped("holds no node of the player's")
            True, _, True ->
              Ok(cast_proc.apply_removals(
                cast:,
                removals: [
                  lasting.NodeOff(cast_id:, unit_id: caster.unit_id),
                ],
                now_ms:,
              ))
          }
      }
  }
}

/// The client's 0x805, the answer of the interaction an activate cast of castMethod 5
/// opened (`opcode.0x805.fields`): 3 says it began and changes nothing; 1 sends the go
/// at once, cancelling the go that waited for the cast time; 0 and 2 fail the cast with 146
/// (ClientSideInteractionFail), which ends it with no go. An answer for a cast that is not
/// live is dropped, since the client sends 0 when a finish closes its window
/// (`opcode.0x7fe.csi`); one for a live cast that waits for no answer, one that names
/// another spell or a result the client never sends is refused.
fn answered(
  cast cast: State,
  answer answer: client_side_interaction_result.ClientSideInteractionResult,
  caster caster: Caster,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Refusal) {
  let cast_id = answer.cast_id
  use <- bool.guard(
    when: interaction_result.to_value(answer.result) > 3,
    return: Error(
      UnknownAnswer(result: interaction_result.to_value(answer.result)),
    ),
  )
  case dict.get(cast.casts, cast_id) {
    Error(Nil) ->
      Ok(
        #(cast, [
          Log(
            level: LogDebug,
            text: "the client answered the interaction of the cast "
              <> int.to_string(cast_id)
              <> ", which is not live",
          ),
        ]),
      )
    Ok(live) ->
      case live.interaction {
        AwaitingAnswer -> answer_taken(cast:, caster:, now_ms:, answer:, live:)
        NoInteraction | AnswerSucceeded -> Error(NoInteractionWaits(cast_id:))
      }
  }
}

/// The answer of a live cast that waits for one, once its spell is the one it names.
fn answer_taken(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  answer answer: client_side_interaction_result.ClientSideInteractionResult,
  live live: Live,
) -> Result(#(State, List(Effect)), Refusal) {
  let cast_id = answer.cast_id
  let expected = live.spell.spell4_base_id.value + 1
  use <- bool.guard(
    when: answer.spell4_base_id_plus_one != expected,
    return: Error(WrongAnswerSpell(
      cast_id:,
      sent: answer.spell4_base_id_plus_one,
      expected:,
    )),
  )
  case answer.result {
    interaction_result.Started ->
      Ok(
        #(cast, [
          Log(
            level: LogDebug,
            text: "the client's interaction of the cast "
              <> int.to_string(cast_id)
              <> " began",
          ),
        ]),
      )
    interaction_result.Other(..) ->
      Error(UnknownAnswer(result: interaction_result.to_value(answer.result)))
    interaction_result.Succeeded -> {
      let succeeded = Live(..live, interaction: AnswerSucceeded)
      let cast =
        State(..cast, casts: dict.insert(cast.casts, cast_id, succeeded))
      let #(cast, cancelled) =
        cast_state.cancel_timers(cast:, matching: fn(due) {
          due == Go(cast_id:, phase: 0)
        })
      let #(cast, going) = asked(cast:, caster:, now_ms:, cast_id:, phase: 0)
      Ok(#(cast, list.append(cancelled, going)))
    }
    interaction_result.Failed | interaction_result.CancelledBeforeStart ->
      Ok(persistence_end(
        cast:,
        caster:,
        now_ms:,
        cast_id:,
        result: cast_result.ClientSideInteractionFail,
      ))
  }
}

/// What a cancel the client may send ends: an open charge with its threshold, or
/// a live cast.
fn cancelling(
  cast cast: State,
  cancel cancel: CancelCast,
  caster caster: Caster,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let reason = cast_result.to_value(cancel.reason)
  case reason == 0, cast_press.open_charge_of(cast:, cast_id: cancel.cast_id) {
    True, None -> #(State(..cast, current: None), [
      Log(
        level: LogDebug,
        text: "the client ended the threshold of the cast "
          <> int.to_string(cancel.cast_id)
          <> ", which is not open",
      ),
    ])
    True, Some(threshold) | False, Some(threshold) ->
      // The client clears the player's current cast before it sends, whatever cast
      // that is (`cast.current_cast`); the base cast of the charge ends with the
      // threshold.
      close_threshold(
        cast: State(..cast, current: None),
        ability: threshold.ability,
        now_ms:,
      )
    False, None -> {
      let cast = State(..cast, current: None)
      case dict.get(cast.casts, cancel.cast_id) {
        Error(Nil) -> #(cast, [
          Log(
            level: LogDebug,
            text: "the client ended the cast "
              <> int.to_string(cancel.cast_id)
              <> ", which is not live",
          ),
        ])
        Ok(live) ->
          end_live_cast(cast:, caster:, cast_id: cancel.cast_id, live:, now_ms:)
      }
    }
  }
}

/// A live cast the client cancelled stops: its waiting go and finish timers are
/// cancelled and it ends as after its last go (`finish_or_linger`): a cancel ends no
/// buff, so a cast that holds a node with life left lingers. A cast of
/// `EndsStealthAfterLastGo` that stops after at least one go and before its last ends
/// the other casts' stealth as it stops, since the goes that ran applied their effects;
/// one that stops before any go keeps it (`Spell4.spellCastStealthChange.break`; the
/// server's choice for the stop, the client giving no case). A death or leaving drops
/// every source already, so a 0x801 is the only stop that reaches this.
fn end_live_cast(
  cast cast: State,
  caster caster: Caster,
  cast_id cast_id: Int,
  live live: Live,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, cancels) = cast_press.stop_pending(cast:, cast_id:)
  let #(cast, finished) = finish_or_linger(cast:, cast_id:, live:, now_ms:)
  let stopped_early =
    live.spell.stealth_change == spell_plan.EndsStealthAfterLastGo
    && live.gone > 0
    && live.gone < spell_plan.go_count(spell: live.spell)
  let #(cast, broken) = case stopped_early {
    True ->
      cast_proc.stealth_ended(
        cast:,
        caster:,
        sources: cast_press.other_casts_sources(cast:, cast_id:),
        now_ms:,
      )
    False -> #(cast, [])
  }
  #(cast, list.flatten([cancels, finished, broken]))
}

/// A timer of the rule fired: a go, a finish, a child cast, the held press or a
/// threshold's time. `heal_rolls` are the critical and multi-heal rolls of the heal ticks
/// on the caster that fall due with it (`cast_tick.heal_rolls_needed`), one draw for each in
/// order; a tick with none left is a plain, single heal.
pub fn timer_fired(
  cast cast: State,
  timer timer: TimerId,
  caster caster: Caster,
  now now: Now,
  heal_rolls heal_rolls: List(hit.HealDraw),
) -> #(State, List(Effect)) {
  use <- settled_then_released(
    cast:,
    fired: cast_proc.timer_fired(cast:, timer:),
    own: [],
    caster:,
    now_ms: now.monotonic_ms,
  )
  fire(cast:, timer:, caster:, now:, heal_rolls:)
}

/// A channel's finish timer fired: the cast ends, or, when a go's strike round is still
/// open, waits for that round, since the go's 0x7f4 comes before the 0x7fe
/// (`cast.channel_sequence`). The go that closes the last round ends it, and the
/// round's deadline bounds the wait (`strike`).
fn finish_fired(
  cast cast: State,
  cast_id cast_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.casts, cast_id) {
    Error(Nil) -> #(cast, [])
    Ok(live) ->
      case live.gone < spell_plan.go_count(spell: live.spell) {
        True -> #(
          State(
            ..cast,
            casts: dict.insert(
              cast.casts,
              cast_id,
              Live(..live, finish_due: True),
            ),
          ),
          [],
        )
        False -> finish_or_linger(cast:, cast_id:, live:, now_ms:)
      }
  }
}

/// How a tick of a periodic Proxy aimed at the caster or the primary target starts its child,
/// for `cast_tick.ticks_due`: the named spell on the unit the row ticks on, the caster or the
/// player a bag press named, as a child of the holder, the holder's root as its root, counting
/// no quest objective and reading the item's value the holder's cast was pressed from, as a
/// proc's spell does. A Proxy aimed at the area starts its children through `children` once the
/// connection has found the units (`proxy_tick_units_found`).
fn tick_child_started(
  now_ms now_ms: Int,
) -> fn(State, Caster, Holder, Proxy, Int) -> #(State, List(Effect)) {
  fn(cast: State, caster: Caster, holder: Holder, proxy: Proxy, unit_id: Int) {
    child_started(
      cast:,
      caster:,
      now_ms:,
      spell: proxy.spell,
      root: holder.root,
      parent: holder.spell.spell4_id,
      primary_target: unit_id,
      // A Proxy aimed at the caster truly starts its child there. A tick on the caster of
      // any other Proxy borrows it as a stand-in (`cast_tick.proxies_ticking`).
      named_player: case
        holder.named_creature == Some(unit_id)
        || { unit_id == caster.unit_id && proxy.target != spell_plan.OnCaster }
      {
        True -> None
        False -> Some(unit_id)
      },
      named_creature: case holder.named_creature == Some(unit_id) {
        True -> Some(unit_id)
        False -> None
      },
      counted_with: WithNothing,
      from: holder.handed_down,
      fired: holder.fired,
      placed: holder.placed,
    )
  }
}

fn fire(
  cast cast: State,
  timer timer: TimerId,
  caster caster: Caster,
  now now: Now,
  heal_rolls heal_rolls: List(hit.HealDraw),
) -> #(State, List(Effect)) {
  case dict.get(cast.timers, timer) {
    Error(Nil) -> #(cast, [])
    Ok(due) -> {
      let cast = State(..cast, timers: dict.delete(cast.timers, timer))
      let now_ms = now.monotonic_ms
      case due {
        Go(cast_id:, phase:) -> asked(cast:, caster:, now_ms:, cast_id:, phase:)
        Tick(cast_id:, ..) ->
          cast_tick.ticks_due(
            cast:,
            caster:,
            now_ms:,
            cast_id:,
            start_child: tick_child_started(now_ms:),
            heal_rolls:,
          )
        Finish(cast_id:) -> finish_fired(cast:, cast_id:, now_ms:)
        StartChild(
          root:,
          parent:,
          proxy:,
          primary_target:,
          named_player:,
          named_creature:,
          counted_with:,
          from:,
          fired:,
          placed:,
        ) ->
          child_started(
            cast:,
            caster:,
            now_ms:,
            spell: proxy.spell,
            root:,
            parent:,
            primary_target:,
            named_player:,
            named_creature:,
            counted_with:,
            from:,
            fired:,
            placed:,
          )
        NodesEnd(cast_id:) -> {
          let #(cast, ticks) =
            cast_tick.ticks_due(
              cast:,
              caster:,
              now_ms:,
              cast_id:,
              start_child: tick_child_started(now_ms:),
              heal_rolls:,
            )
          let #(cast, ended) = nodes_ended(cast:, cast_id:, now_ms:)
          #(cast, list.append(ticks, ended))
        }
        StateEnd(spell4_id:, unit_id:, state:) -> #(cast, [
          cast_frame.control_logged(
            caster_unit_id: caster.unit_id,
            unit_id:,
            spell4_id:,
            state:,
            removed: True,
          ),
        ])
        ModifierStart(source:, change:) -> #(cast, [
          CasterChangeStarts(source:, change:),
        ])
        ModifierEnd(source:) -> #(cast, [CasterChangeEnds(source:)])
        PlayerChangeEnd(unit_id:, source:) ->
          cast_control.player_change_ended(cast:, unit_id:, source:)
        RestrictionEnd(source:) ->
          cast_control.restriction_ended(cast:, source:)
        TargetModifierStart(on:, modifier:) ->
          cast_control.target_modifier_started(cast:, on:, modifier:)
        ForcedMoveStart(on:, move:) ->
          cast_control.throw_started(cast:, on:, move:)
        CooldownModifierStarts(source:, modifier:, kept:) ->
          cooldown_applied(cast:, source:, modifier:, kept:, now_ms:)
        CooldownModifierEnds(source:) -> #(
          State(..cast, cooldowns: cooldown.drop(book: cast.cooldowns, source:)),
          [],
        )
        ProcDue(source:, row:, at:) ->
          proc_due(cast:, caster:, now_ms:, source:, row:, at:)
        QuestAdvanceDue(advances:, with:) -> #(cast, [
          QuestAdvanced(advances:, with:),
        ])
        RepeatHeld -> #(cast_press.repeat_fired(cast:, timer:), [])
        StartHeld ->
          case cast.held {
            None -> #(cast, [])
            Some(Held(origin:, resolution:, ..)) ->
              press_of(
                cast: State(..cast, held: None),
                caster:,
                now_ms:,
                origin:,
                resolution:,
              )
          }
        WindowEnd(spell4_id:) -> window_ended(cast:, spell4_id:, now_ms:)
        ChargeLevel(spell4_id:, level:) ->
          charge_level_reached(cast:, spell4_id:, level:)
        ChargeStep(base:) -> charge_step_ended(cast:, caster:, base:)
        FieldLook(cast_id:) -> field_look_due(cast:, cast_id:, now_ms:)
        DrainDue(cast_id:, spell:, dealt:, fired: _) -> #(
          cast,
          drain.paid(dealt:, caster:, cast_id:, spell4_id: spell.spell4_id),
        )
      }
    }
  }
}

/// The round of a go closed with `struck`, the units it named in the order of its
/// selection: the go's 0x7f4 with a target info for each (`in_area` are the units its area
/// chose, which it marks: `cast_frame.go_message`), the
/// 0x7fb of the deflected ones, the spell's own cooldown at its first go, the
/// Proxies of the phase (a Proxy aimed at each struck unit starts one child for each
/// Hit unit and none for a deflect, and none for a Proxy whose gate against the
/// caster does not pass) and the finish after the last go. A cast that is no longer
/// live, because the client ended it while the round was open, has no go and writes
/// nothing: the hits stand, and they raise their events (`cast_proc.hit_events`) for the spell of the
/// cast while it is held, else for `spell`, the go's spell as the areas name it by its
/// Spell4 id (`GoAsked.spell4_id`); a go the areas do not name strikes nobody. A go of a fired
/// cast raises none, and `fired` is the cast's flag as the go was asked (`GoAsked.fired`), which
/// answers for a cast the client ended while the round was open. `poses` are
/// the Hit units' ground points and yaws as the caster's picture holds them when the round
/// closes, by unit id, which a Proxy's target gate reads (`children`); a Hit unit with none is not shown any more. `indexes` are the
/// checklist indexes their 0x262 carried, by unit id, which a type 94 condition of that gate
/// reads; a unit with none has no creature in the check. `units` are what each unit is, by
/// unit id (`prerequisite.FirstUnit`), which a type 38 condition of that gate reads; a unit
/// with none is unknown to the check. `rolls` are the
/// rolls the go's type 37 conditions take (`cast_gate.rolls_needed`), in the order the conditions
/// are checked. `gates_passed` are the effect ids of the gates each struck unit passed, by unit
/// id (genesis_prime/unit/spell/strike `Went`): a go row with a gate on the struck creature
/// (`spell_plan.StruckGate`) starts and is listed on a unit only when that unit's entry lists the
/// row, whichever part of the row's aim names the unit, the primary target included, and
/// whatever the round's outcome for it: a unit that deflected still has its entry, and a unit
/// that refused or never answered has none, so a gated row applies on it never. A row with no
/// gate is unaffected. `heal_rolls` are the critical and multi-heal rolls of the go's
/// heals on the caster (`cast_heal.heal_rolls_needed`), one draw for each such row in the order
/// of its rows; a heal with none left is a plain, single heal. `node_left_out` is, by unit id, why a struck
/// creature's node is not made (genesis_prime/unit/spell/strike `Went`): the go lists the unit with
/// its blows and the states it took and makes no node there (no view, no modifier), a unit left
/// with no effect info is left out of the go whole (a node with none still makes a buff,
/// `opcode.0x7f4.first_start`), and each `StackRefused` result is written as a 0x7fc after the
/// go's 0x7fd (`opcode.0x7fc.timing`).
///
/// `stack_lodged` is each creature, as unit id and life, whose ledger may hold this cast's entry
/// (genesis_prime/unit/spell/strike `Went`). The cast rule, which knows the nodes it holds,
/// decides for each: when the cast holds a node of `cast_id` on that unit in that life after the
/// go (made by it, or by an earlier go), the entry stands for that node and nothing is told, and
/// the node's own end tells `CastViewEnds`; when it holds none (the cast is no longer live at the
/// go, the round timed out, the node row's gate failed or the node was never made), the cast
/// tells that creature `CastViewEnds`, after the strike on the map's order, which drops the entry
/// (`stack_ledger.view_ended`). So `CastViewEnds` means the cast holds no node on the creature,
/// and a cast never leaves an entry the go did not back with a node.
pub fn went(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  cast_id cast_id: Int,
  phase phase: Int,
  spell asked_spell: Result(Spell, Nil),
  struck struck: List(Struck),
  gates_passed gates_passed: Dict(Int, List(Int)),
  node_left_out node_left_out: Dict(Int, strike_tell.NodeLeftOut),
  stack_lodged stack_lodged: List(#(Int, Int)),
  in_area in_area: List(Int),
  poses poses: Dict(Int, area.Pose),
  indexes indexes: Dict(Int, Int),
  units units: Dict(Int, prerequisite.FirstUnit),
  rolls rolls: List(Int),
  heal_rolls heal_rolls: List(hit.HealDraw),
  fired asked_fired: Bool,
) -> #(State, List(Effect)) {
  let lands = cast_proc.go_lands_spell(cast:, cast_id:)
  let fired = cast_proc.cast_fired(cast:, cast_id:, removed: asked_fired)
  let own =
    cast_state.holder_of(cast:, cast_id:)
    |> result.map(fn(holder) { holder.spell })
    |> result.lazy_or(fn() { asked_spell })
    |> result.map(fn(spell) {
      list.append(
        cast_proc.hit_events(spell:, struck:, application: cast_state.Direct),
        case lands {
          True -> cast_proc.landed_events(spell:, struck:)
          False -> []
        },
      )
    })
    |> result.unwrap([])
  let #(cast, effects) = {
    use <- settled_then_released(
      cast:,
      fired:,
      own:,
      caster:,
      now_ms: now.monotonic_ms,
    )
    go(
      cast:,
      caster:,
      now_ms: now.monotonic_ms,
      cast_id:,
      phase:,
      in_area:,
      struck:,
      gates_passed:,
      poses:,
      indexes:,
      units:,
      rolls:,
      heal_rolls:,
      node_left_out:,
    )
  }
  #(lodged_recorded(cast:, caster:, cast_id:, stack_lodged:), effects)
}

/// The creatures whose ledger may hold the cast's entry (`stack_lodged`) on which the cast holds
/// no node of its own after the go, recorded as told, so the next compare of the player's casts
/// with what its creatures were told ends their view (`creature_view.compared`): the creature
/// then drops the entry. A creature the cast holds a node on, from this go or an earlier one,
/// is left to that node's own end.
fn lodged_recorded(
  cast cast: State,
  caster caster: Caster,
  cast_id cast_id: Int,
  stack_lodged stack_lodged: List(#(Int, Int)),
) -> State {
  let held =
    list.filter_map(
      cast_state.creature_views(cast:, caster_unit_id: caster.unit_id),
      fn(entry) {
        let #(_, view, target) = entry
        case view.cast_id == cast_id {
          True -> Ok(target.unit_id)
          False -> Error(Nil)
        }
      },
    )
  State(
    ..cast,
    creature_told: list.fold(stack_lodged, cast.creature_told, fn(told, lodged) {
      let #(unit_id, life) = lodged
      case
        list.contains(held, unit_id) || dict.has_key(told, #(cast_id, unit_id))
      {
        True -> told
        False ->
          dict.insert(
            told,
            #(cast_id, unit_id),
            cast_state.Told(
              life:,
              target: unit_casts.ViewTarget(unit_id:, count: 0, effects: []),
            ),
          )
      }
    }),
  )
}

/// A go of a live cast is asked: its first go pays the cast's reserved costs, a later
/// go of a pressed channel pays the spell's costs again (`cast_cost.pulse_costs`) and
/// ends the channel as a cancel does when the caster cannot, then the connection
/// selects the go's targets and strikes them, and answers with `went` when the round
/// closes. A cast that is not live has no go, and an activate cast of castMethod 5 has
/// none until the client has answered 1 (`answered` asks again).
fn asked(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  cast_id cast_id: Int,
  phase phase: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.casts, cast_id) {
    Error(Nil) -> #(cast, [])
    Ok(Live(interaction: AwaitingAnswer, ..)) -> #(cast, [])
    Ok(live) -> {
      // The first go pays what the accept reserved as its strike begins: creatures
      // apply the round's hits as soon as they are told, so they are always paid for,
      // and the go's gates and gains read the paid caster (the server's choice: the
      // order at one go is not recorded).
      let reserved = live.reserved
      let first = live.goes_asked == 0
      let asked_live =
        Live(..live, reserved: [], goes_asked: live.goes_asked + 1)
      let cast =
        State(..cast, casts: dict.insert(cast.casts, cast_id, asked_live))
      let pulse = cast_cost.pulse_costs(spell: live.spell, parent: live.parent)
      case first, pulse {
        False, [_, ..] ->
          case
            cast_cost.costs_paid(
              costs: pulse,
              resources: cast_cost.unreserved(
                cast:,
                resources: caster.resources,
              ),
            )
          {
            Ok(paid) ->
              went_asked(
                cast:,
                caster:,
                now_ms:,
                cast_id:,
                phase:,
                live: asked_live,
                payments: paid.payments,
              )
            // The channel's pulse cannot be paid: it ends as a cancel ends it, with
            // a 0x7fe alone. No 0x7f9 is written, since the client destroys every
            // target node on one while the server keeps nodes with life left (the
            // server's choice: the client has no rule for a channel that runs dry).
            Error(cast_state.Unpaid(..))
            | Error(cast_state.Unheld(..))
            | Error(cast_state.UnreadSpend(..)) ->
              end_live_cast(cast:, caster:, cast_id:, live: asked_live, now_ms:)
          }
        _, _ ->
          went_asked(
            cast:,
            caster:,
            now_ms:,
            cast_id:,
            phase:,
            live: asked_live,
            payments: reserved,
          )
      }
    }
  }
}

/// A go whose costs are settled: the payments, then the go's strike.
fn went_asked(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  cast_id cast_id: Int,
  phase phase: Int,
  live live: Live,
  payments payments: List(Payment),
) -> #(State, List(Effect)) {
  case live.activation {
    // An activate cast selects no targets: its go names the activated unit alone.
    Some(_) -> {
      let #(cast, going) =
        go(
          cast:,
          caster:,
          now_ms:,
          cast_id:,
          phase:,
          in_area: [],
          struck: [],
          gates_passed: dict.new(),
          poses: dict.new(),
          indexes: dict.new(),
          units: dict.new(),
          rolls: [],
          heal_rolls: [],
          node_left_out: dict.new(),
        )
      #(cast, list.append(cast_cost.paying(payments:), going))
    }
    None -> #(
      cast,
      list.append(cast_cost.paying(payments:), [
        Strike(asked: GoAsked(
          cast_id:,
          phase:,
          spell4_id: live.spell.spell4_id,
          primary_target: live.primary_target,
          spent: live.spent,
          started_at: live.started_at,
          fired: live.fired,
        )),
      ]),
    )
  }
}

/// The earliest node of the cast `cast_id` has ended, live or lingering: the nodes
/// whose life is over are dropped and written 0x811, and the timer starts again for the
/// next end. A lingering cast left with no node ends with its 0x7fe instead. A cast
/// that holds nothing any more has no frame. The ticks of an ended node stop with it.
fn nodes_ended(
  cast cast: State,
  cast_id cast_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case cast_state.holder_of(cast:, cast_id:) {
    Error(Nil) -> #(cast, [])
    Ok(holder) -> {
      let #(ended, kept) =
        cast_tick.ended_and_kept(
          nodes: holder.nodes,
          ticking: holder.ticking,
          now_ms:,
        )
      case ended {
        [] -> cast_tick.rearmed(cast:, cast_id:, now_ms:)
        [_, ..] -> {
          let #(cast, ticks) =
            cast_tick.ticks_dropped_on(
              cast:,
              cast_id:,
              unit_ids: cast_state.sorted_units(ended),
            )
          let #(cast, started) =
            cooldowns_started_at_node_end(
              cast:,
              cast_id:,
              spell: holder.spell,
              unit_ids: cast_state.sorted_units(ended),
              now_ms:,
            )
          let #(cast, healed) =
            cast_tick.heals_landed_at_node_end(
              cast:,
              cast_id:,
              unit_ids: cast_state.sorted_units(ended),
            )
          let #(cast, modifiers) =
            cast_proc.caster_modifiers_ended(
              cast:,
              cast_id:,
              spell: holder.spell,
              unit_ids: cast_state.sorted_units(ended),
            )
          let #(cast, on_units) =
            cast_control.units_ended(
              cast:,
              cast_id:,
              unit_ids: cast_state.sorted_units(ended),
            )
          let states = cast_control.until_removed_ended(cast_id:, nodes: ended)
          let #(cast, left) =
            cast_proc.nodes_left(
              cast:,
              cast_id:,
              holder:,
              nodes: dict.from_list(kept),
              now_ms:,
            )
          #(
            cast,
            list.flatten([
              ticks,
              cast_tick.nodes_ended_frames(
                cast_id:,
                holder:,
                ended:,
                kept:,
                field: dict.has_key(cast.fields, cast_id),
              ),
              started,
              healed,
              modifiers,
              on_units,
              states,
              left,
            ]),
          )
        }
      }
    }
  }
}

/// A tick's strike round closed (genesis_prime/unit/spell/strike `Ticked`): a landed tick
/// writes the 0x7f8 to the caster and broadcasts `CastTicked`, and a killing one
/// then drops the unit's ticks; a deflected or immune tick writes nothing and the ticks
/// go on; a refused tick or one left out at the deadline (`None`) writes nothing and
/// drops the unit's ticks. A tick whose row was dropped while its round was open, or
/// whose schedule a later go started again, writes nothing. A node end that waited for
/// the round goes on (`nodes_ended`).
pub fn ticked(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  asked asked: TickAsked,
  struck struck: Option(Struck),
) -> #(State, List(Effect)) {
  // A landed tick of a row the cast still holds raises the events of a hit (a guess: no
  // source says a periodic damage tick is a hit for a Proc).
  let own = case
    struck,
    cast_state.holder_of(cast:, cast_id: asked.cast_id)
    |> result.try(fn(holder) {
      dict.get(
        holder.ticking,
        cast_state.tick_key(unit_id: asked.unit_id, effect_id: asked.effect_id),
      )
      |> result.map(fn(_) { holder })
    })
  {
    Some(one), Ok(holder) ->
      cast_proc.hit_events(
        spell: holder.spell,
        struck: [one],
        application: cast_state.Periodic,
      )
    _, _ -> []
  }
  let fired =
    cast_proc.cast_fired(cast:, cast_id: asked.cast_id, removed: False)
  use <- settled_then_released(
    cast:,
    fired:,
    own:,
    caster:,
    now_ms: now.monotonic_ms,
  )
  tick_closed(cast:, caster:, now_ms: now.monotonic_ms, asked:, struck:)
}

/// The units inside the area of a periodic Proxy's tick are found (the connection's
/// answer to `FindProxyTickUnits`, in the same input): the tick's round closes and the
/// Proxy's child starts on each unit that passes the Proxy's target gate, in the order
/// found, as a go's does (`children`), with the holder's root and spell as the child's root
/// and parent, counting no quest row and reading the item's value the holder's cast was
/// pressed from. `poses`, `indexes` and
/// `first_units` are what the gate reads of the units, as a go's (`went`). A row the cast
/// no longer holds starts and writes nothing. A row a later go armed again starts nothing,
/// but the round of the earlier schedule closes, so a node end that waited for it goes on
/// (`nodes_ended`).
pub fn proxy_tick_units_found(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  asked asked: ProxyTickAsked,
  units units: List(Int),
  poses poses: Dict(Int, area.Pose),
  indexes indexes: Dict(Int, Int),
  first_units first_units: Dict(Int, prerequisite.FirstUnit),
) -> #(State, List(Effect)) {
  let fired =
    cast_proc.cast_fired(cast:, cast_id: asked.cast_id, removed: False)
  use <- settled_then_released(
    cast:,
    fired:,
    own: [],
    caster:,
    now_ms: now.monotonic_ms,
  )
  proxy_tick_closed(
    cast:,
    caster:,
    now_ms: now.monotonic_ms,
    asked:,
    units:,
    poses:,
    indexes:,
    first_units:,
  )
}

/// The children of a periodic Proxy's tick on the units found: the holder's root and spell
/// are the child's root and parent, no quest row is counted, the item's value the holder's cast
/// was pressed from is read, and a tick draws no roll (`children`). A unit found that the
/// caster sees as a player is named as one.
fn proxy_children_found(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  holder holder: Holder,
  proxy proxy: Proxy,
  units units: List(Int),
  poses poses: Dict(Int, area.Pose),
  indexes indexes: Dict(Int, Int),
  first_units first_units: Dict(Int, prerequisite.FirstUnit),
) -> #(State, List(Effect)) {
  let targets = case started_on_the_caster_too(proxy:, holder: holder.spell) {
    True -> list.filter(units, fn(unit_id) { unit_id != caster.unit_id })
    False -> units
  }
  let #(cast, started, _, _) =
    children(
      cast:,
      caster:,
      now_ms:,
      proxy:,
      targets:,
      players: list.filter(targets, fn(unit_id) {
        dict.has_key(caster.players_in_sight, unit_id)
        || unit_id == caster.unit_id
        && proxy.target == spell_plan.OnEachAlly
      }),
      creatures: [],
      root: holder.root,
      parent: holder.spell.spell4_id,
      counted_with: WithNothing,
      from: holder.handed_down,
      fired: holder.fired,
      placed: holder.placed,
      subject: cast_tick.subject_of(cast:, caster:),
      poses:,
      indexes:,
      units: first_units,
      rolls: [],
    )
  #(cast, started)
}

/// The Proxy a ticking row starts a child of, none for a row of another kind.
fn ticking_proxy_of(row row: cast_state.Ticking) -> Result(Proxy, Nil) {
  cast_state.on_tick_kind(
    kind: cast_state.ticking_kind(row:),
    damage: fn(_) { Error(Nil) },
    heal: fn(_, _, _) { Error(Nil) },
    gain: fn(_) { Error(Nil) },
    proxy: fn(proxy, _, _, _) { Ok(proxy) },
  )
}

/// The round of the tick `asked` closed with the units found: the child starts on each unit
/// through `children` when the row is still the one the tick was asked for.
fn proxy_tick_closed(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  asked asked: ProxyTickAsked,
  units units: List(Int),
  poses poses: Dict(Int, area.Pose),
  indexes indexes: Dict(Int, Int),
  first_units first_units: Dict(Int, prerequisite.FirstUnit),
) -> #(State, List(Effect)) {
  round_closed_for(
    cast:,
    cast_id: asked.cast_id,
    key: cast_state.tick_key(
      unit_id: asked.primary_target,
      effect_id: asked.effect_id,
    ),
    now_ms:,
    landing: fn(cast, holder, row) {
      case cast_state.ticking_go(row:) == asked.go, ticking_proxy_of(row:) {
        True, Ok(proxy) ->
          proxy_children_found(
            cast:,
            caster:,
            now_ms:,
            holder:,
            proxy:,
            units:,
            poses:,
            indexes:,
            first_units:,
          )
        _, _ -> #(cast, [])
      }
    },
  )
}

/// The round of a damage tick closed with the creature's answer: what the tick lands
/// (`cast_tick.tick_outcome`).
fn tick_closed(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  asked asked: TickAsked,
  struck struck: Option(Struck),
) -> #(State, List(Effect)) {
  round_closed_for(
    cast:,
    cast_id: asked.cast_id,
    key: cast_state.tick_key(unit_id: asked.unit_id, effect_id: asked.effect_id),
    now_ms:,
    landing: fn(cast, holder, row) {
      let drains = holder.spell.drains
      let #(cast, written) =
        cast_tick.tick_outcome(cast:, row:, asked:, struck:, drains:, now_ms:)
      // A tick's drain is shown at once, whatever its row's delay: a guess, which no client
      // fact settles.
      let paid =
        drain.paid(
          dealt: drain.dealt_in(drains:, struck: option.values([struck])),
          caster:,
          cast_id: asked.cast_id,
          spell4_id: holder.spell.spell4_id,
        )
      #(cast, list.append(written, paid))
    },
  )
}

/// The round a tick of the row `key` of the cast `cast_id` opened closed: the row's round is
/// closed, `landing` gives what the tick lands from the cast, its holder and the row, and the
/// node end that waited for the round goes on (`nodes_ended`). A cast or a row that is gone
/// lands and writes nothing.
fn round_closed_for(
  cast cast: State,
  cast_id cast_id: Int,
  key key: cast_state.TickKey,
  now_ms now_ms: Int,
  landing landing: fn(State, Holder, cast_state.Ticking) ->
    #(State, List(Effect)),
) -> #(State, List(Effect)) {
  case cast_state.holder_of(cast:, cast_id:) {
    Error(Nil) -> #(cast, [])
    Ok(holder) ->
      case dict.get(holder.ticking, key) {
        Error(Nil) -> #(cast, [])
        Ok(row) -> {
          let cast =
            cast_tick.with_ticking(
              cast:,
              cast_id:,
              ticking: dict.insert(
                holder.ticking,
                key,
                cast_state.round_closed(row:),
              ),
            )
          let #(cast, landed) = landing(cast, holder, row)
          let #(cast, ended) = nodes_ended(cast:, cast_id:, now_ms:)
          #(cast, list.append(landed, ended))
        }
      }
  }
}

/// The caster died: each live cast ends with its timers cancelled and 0x7fe to
/// the caster and the map, in cast id order, and its nodes
/// with it, where a 0x801 lets them linger (`end_live_cast`); then the held press, the hold and every open
/// threshold end, and every other timer is cancelled, as when the player leaves
/// (`cast_tick.left`). The client does not end its own casts when it dies (not read,
/// `0x14045e740`), so the server's 0x7fe is the end its viewers see. Every stealth
/// source drops, and a stealthed caster's `StealthChanged` comes after the casts'
/// 0x7fe, followed by the casts of the procs the death fires: the `Died` procs first,
/// then those for the stealth it ended. The casts it leaves are the standing spells',
/// of their trees the children that no time ends, and the licences and buffs of rented mounts:
/// each stays live or lingering with its nodes, its modifiers, its pending timers, its stealth sources, its procs and its field,
/// and nothing is written for it (`cast_proc.standing_set_aside`); the delayed fires of its
/// procs are the exception, dropped with their timers cancelled, since the holder they wait
/// for is gone (`cast_proc.proc_fires_dropped`).
/// That a spell a source holds outlasts its holder's death is a retail rule the client does
/// not state: its code ends no node at a death (`cast.target_node_end`, `0x14045e740`).
pub fn died(
  cast cast: State,
  caster _caster: Caster,
  now now: Now,
) -> #(State, List(Effect)) {
  use <- settled(cast:, fired: False, own: [
    proc_event.Event(
      trigger: spell_plan.Died,
      other_unit: None,
      spell: None,
      holder: None,
    ),
  ])
  let #(cast, unsummoned) =
    summon_stepped(cast:, input: summon.OwnerDied, now_ms: now.monotonic_ms)
  let #(cast, dismounted) =
    ride_applied(cast:, input: ride.OwnerDied, now_ms: now.monotonic_ms)
  let #(cast, ended) = all_ended(cast:, now:)
  #(cast, list.flatten([unsummoned, dismounted, ended]))
}

/// The caster left combat: the combat flag of its life (genesis_prime/unit/life/player_life
/// `CombatLeft`) went off. The only effects are the casts of the procs held for it.
pub fn combat_left(
  cast cast: State,
  caster _caster: Caster,
  now _now: Now,
) -> #(State, List(Effect)) {
  use <- settled(cast:, fired: False, own: [
    proc_event.Event(
      trigger: spell_plan.LeftCombat,
      other_unit: None,
      spell: None,
      holder: None,
    ),
  ])
  #(cast, [])
}

/// The caster's action set is now one that holds `bases`: each summon whose spell is not
/// among them ends.
pub fn action_set_changed(
  cast cast: State,
  caster _caster: Caster,
  bases bases: Set(Spell4BaseId),
  now now: Now,
) -> #(State, List(Effect)) {
  summons_told(cast:, input: summon.ActionSetChanged(bases:), now:)
}

/// One input of the ride rule that comes from outside a cast: what it ends, and the casts
/// that end with it.
pub fn ride_stepped(
  cast cast: State,
  input input: ride.Input,
  now now: Now,
) -> #(State, List(Effect)) {
  use <- settled(cast:, fired: False, own: [])
  ride_applied(cast:, input:, now_ms: now.monotonic_ms)
}

/// One input to the ride rule, carried out: a mount made or left is told to the unit, and the
/// ride's cast ends early when the rule says so.
fn ride_applied(
  cast cast: State,
  input input: ride.Input,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(ride, effects) = ride.step(state: cast.ride, input:)
  list.fold(effects, #(State(..cast, ride:), []), fn(so_far, effect) {
    let #(cast, done) = so_far
    let #(cast, more) = case effect {
      ride.Boarded(ride:) -> #(cast, [RideBoarded(ride:)])
      ride.Left(ride:) -> #(cast, [RideLeft(ride:)])
      ride.EndCast(cast_id:) ->
        cast_ended_by_id(cast:, cast_id:, now_ms:)
        |> result.unwrap(#(cast, []))
    }
    #(cast, list.append(done, more))
  })
}

/// The Disembark rows that passed this go and land on the caster (`lands_on_the_caster`): one or
/// more asks the ride rule to leave, which changes nothing on foot.
fn dismounts_applied(
  cast cast: State,
  caster caster: Caster,
  live live: Live,
  applied applied: Applied,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let lands =
    list.any(applied.passed, fn(planned) {
      case spell_plan.as_dismount(kind: planned.kind) {
        Ok(row) ->
          spell_plan.lands_on_the_caster(
            aim: row.aim,
            primary_target_is_caster: live.primary_target == caster.unit_id,
          )
        Error(Nil) -> False
      }
    })
  use <- bool.guard(when: !lands, return: #(cast, []))
  ride_applied(cast:, input: ride.LeaveAsked, now_ms:)
}

/// The pet rows that passed this go, each given to the summon rule, whose pet the cast holds.
/// Their gates were checked with the go's other rows on the caster, as a mount row's are.
fn pets_applied(
  cast cast: State,
  caster caster: Caster,
  cast_id cast_id: Int,
  live live: Live,
  phase phase: Int,
  applied applied: Applied,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let inputs =
    list.filter_map(applied.passed, fn(planned) {
      spell_plan.as_pet(kind: planned.kind)
    })
    |> list.map(fn(row) {
      summon.Summoned(
        owner: caster.unit_id,
        key: summon.Key(cast_id:, effect_id: row.effect_id, phase:),
        spell4_id: live.spell.spell4_id,
        spell4_base: live.spell.spell4_base_id,
        kind: row.kind,
        bot: summon.Bot(creature_id: row.creature_id, attack: row.attack),
        alive: !caster.dead,
      )
    })
  summons_stepped(cast:, inputs:, now_ms:)
}

/// The mount rows that passed this go, each given to the ride rule. Their gates were checked
/// with the go's other rows on the caster (`cast_control.lasting_applied`).
fn mounts_applied(
  cast cast: State,
  caster caster: Caster,
  cast_id cast_id: Int,
  applied applied: Applied,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  list.filter_map(applied.passed, fn(planned) {
    spell_plan.as_mount(kind: planned.kind)
  })
  |> list.fold(#(cast, []), fn(so_far, row) {
    let #(cast, done) = so_far
    let #(cast, more) =
      ride_applied(
        cast:,
        input: ride.Mounted(
          owner: caster.unit_id,
          key: ride.Key(cast_id:, effect_id: row.effect_id),
          mount: ride.Mount(
            creature_id: row.creature_id,
            vehicle_id: row.vehicle_id,
            board_display_id: row.board_display_id,
          ),
          alive: !caster.dead,
        ),
        now_ms:,
      )
    #(cast, list.append(done, more))
  })
}

/// A ride whose cast no longer holds its mount row on the caster ends: the buff was taken
/// off, a row removed it or its persistence failed.
fn rides_reconciled(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case ride.riding(state: cast.ride) {
    Some(ride.Ride(key:, ..)) ->
      case holds_mount_row(cast:, unit_id: caster.unit_id, key:) {
        True -> #(cast, [])
        False ->
          ride_applied(cast:, input: ride.CastEnded(key.cast_id), now_ms:)
      }
    None -> #(cast, [])
  }
}

/// Whether the ride's cast still lists its mount row in its node on the unit.
fn holds_mount_row(
  cast cast: State,
  unit_id unit_id: Int,
  key key: ride.Key,
) -> Bool {
  {
    use holder <- result.try(cast_state.holder_of(cast:, cast_id: key.cast_id))
    use node <- result.map(dict.get(holder.nodes, unit_id))
    list.any(node.effects, fn(effect) {
      case effect {
        lasting.Listed(effect_id:, ..) -> effect_id == key.effect_id
        lasting.LifeOnly(..) -> False
      }
    })
  }
  |> result.unwrap(False)
}

/// The client's 0x82f for the vanity pet of `base` (`opcode.0x82f`). Both buttons of the
/// collection window send it: the pet of that base being out, it goes, as a dismiss from a bar
/// would take it; else its own spell is cast, checked as a press is (`unnumbered_press`). A base
/// the caster holds no pet of, and a press the check refuses, write a debug line and nothing to
/// the client, which the message gives no cast id to answer.
pub fn pet_asked(
  cast cast: State,
  caster caster: Caster,
  base base: Spell4BaseId,
  plans plans: spell_plan.Plans,
  now now: Now,
) -> #(State, List(Effect)) {
  case summon.pet(cast.summons) {
    Some(pet) if pet.spell4_base == base ->
      dismissed(cast:, unit_ids: [pet.unit_id], now:)
    Some(_) | None -> pet_called(cast:, caster:, base:, plans:, now:)
  }
}

/// The cast of the spell of the pet of `base` that the caster holds.
fn pet_called(
  cast cast: State,
  caster caster: Caster,
  base base: Spell4BaseId,
  plans plans: spell_plan.Plans,
  now now: Now,
) -> #(State, List(Effect)) {
  let refused = fn(why) {
    #(cast, [
      Log(
        level: LogDebug,
        text: "the vanity pet of Spell4Base "
          <> int.to_string(base.value)
          <> " is not summoned: "
          <> why,
      ),
    ])
  }
  let held =
    list.any(caster.collected, fn(held) {
      held.base == base && held.kind == ability_book.Pet
    })
  case held, spell_plan.in_plans(plans:, base:) {
    True, Ok(spell) ->
      case unnumbered_press(cast:, caster:, spell:, now:) {
        Ok(started) -> started
        Error(PressRefused(result:)) ->
          refused("result " <> int.to_string(cast_result.to_value(result)))
        Error(PressNotBuilt(why:, ..)) -> refused("the spell " <> why)
      }
    _, _ -> refused("the caster holds no such pet")
  }
}

/// The caster dismissed these summoned units from its pet bar: each ends, with its limiter.
pub fn dismissed(
  cast cast: State,
  unit_ids unit_ids: List(Int),
  now now: Now,
) -> #(State, List(Effect)) {
  summons_told(cast:, input: summon.Dismissed(unit_ids:), now:)
}

/// The caster leaves its map: every summon ends, with its limiter, and its ride.
pub fn owner_left(cast cast: State, now now: Now) -> #(State, List(Effect)) {
  use <- settled(cast:, fired: False, own: [])
  let now_ms = now.monotonic_ms
  let #(cast, unsummoned) =
    summon_stepped(cast:, input: summon.OwnerLeft, now_ms:)
  let #(cast, dismounted) = ride_applied(cast:, input: ride.OwnerLeft, now_ms:)
  #(cast, list.append(unsummoned, dismounted))
}

/// An input of the summon rule that no cast's own go brings.
fn summons_told(
  cast cast: State,
  input input: summon.Input,
  now now: Now,
) -> #(State, List(Effect)) {
  use <- settled(cast:, fired: False, own: [])
  summon_stepped(cast:, input:, now_ms: now.monotonic_ms)
}

/// The caster's 0x96, a press of a pet bar button that places its spell on the ground
/// (`opcode.0x96`). `spell` is the button's, `Error` when no bot is out or the slot shows no
/// such button, which refuses it unknown (4), as does a unit named or a point of no finite
/// numbers. It is judged as a quest button's press is and its point as a placed press's is,
/// is cast on the caster at the point, and its last go raises `Completed` with the point.
pub fn go_to(
  cast cast: State,
  press press: cast_bar_shortcut.CastBarShortcut,
  spell spell: Result(Spell, Nil),
  caster caster: Caster,
  now now: Now,
) -> Result(#(State, List(Effect)), Refusal) {
  use <- bool.guard(
    when: press.client_cast_id == 0,
    return: Error(NoClientCastId),
  )
  let now_ms = now.monotonic_ms
  go_to_pressed(cast:, press:, spell:, caster:, now_ms:)
  |> result.map(fn(taken) { continued(taken:, caster:, now_ms:) })
  |> result.map(fn(taken) {
    settled(cast:, fired: False, own: [], step: fn() { taken })
  })
}

fn go_to_pressed(
  cast cast: State,
  press press: cast_bar_shortcut.CastBarShortcut,
  spell spell: Result(Spell, Nil),
  caster caster: Caster,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Refusal) {
  let client_cast_id = press.client_cast_id
  let unknown = fn(spell4_id) {
    Ok(#(cast, [cast_frame.refused_unknown(client_cast_id:, spell4_id:)]))
  }
  case spell, placed_point(x: press.x, y: press.y, z: press.z) {
    Error(Nil), _ -> unknown(0)
    Ok(spell), Ok(point) if press.target_unit_id == 0 -> {
      let spot = press_target.placed_at(caster:, point:)
      let role =
        Shortcut(interaction: NoInteraction, aimed: None, from: GoTo(spot:))
      case
        press_checked(
          cast:,
          caster:,
          now_ms:,
          client_cast_id:,
          spell:,
          role:,
          target_subject: None,
          level_refusal: None,
        )
      {
        Error(taken) -> taken
        Ok(paid) ->
          case press_target.point_refusal(spell:, caster:, point:) {
            Some(Refuse(result:)) ->
              Ok(
                #(cast, [
                  cast_frame.refused(
                    client_cast_id:,
                    spell4_id: spell.spell4_id.value,
                    result:,
                  ),
                ]),
              )
            Some(_) | None ->
              Ok(
                press_started(
                  cast:,
                  caster:,
                  now_ms:,
                  client_cast_id:,
                  spell:,
                  primary_target: caster.unit_id,
                  role:,
                  paid:,
                  placed: Some(spot),
                  dropping: fn(cast) { #(cast, []) },
                ),
              )
          }
      }
    }
    Ok(spell), _ -> unknown(spell.spell4_id.value)
  }
}

/// The end of an input in the world: each live or lingering cast whose spell's
/// persistence condition no longer holds ends, in cast id order, the lowest first,
/// checked again after each end (it can break another's condition), and a press held
/// for the current cast it cleared starts. The client never evaluates a persistence
/// column (`Spell4.prerequisiteIdCasterPersistence`), so when to check and how to end
/// are the server's: after every input, which is exact and needs no timer. A cast ends
/// with 0x7f9 {cast id, 282 or 283, the caster, 0}, which destroys its nodes and so ends
/// its buff, then the 0x7fe that takes it out of the client's table, and is told to the
/// map as a finish (`opcode.0x7f9`, `cast.target_node_end`). CasterPersistence
/// (282) is checked before TargetPersistence (283), the caster the first unit and the
/// cast's primary target the second; TargetPersistence is checked only for a cast the
/// caster itself is the target of, since no creature's state is held here. A press held
/// for the current cast it cleared starts, and a held key repeats, as after any input;
/// the casts they start are checked in turn. A condition
/// of a type not read, a roll (none is drawn) and a creature target keep the cast, with
/// one debug line for the spell. `place_of` gives where a unit the player sees stands,
/// which the arc of a caster persistence reads of the cast's primary target. A ride ends
/// when its cast no longer holds its mount row (`rides_reconciled`), before and after the
/// persistence checks.
pub fn persisted(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  place_of place_of: fn(Int) -> Result(Place, Nil),
) -> #(State, List(Effect)) {
  use <- settled(cast:, fired: False, own: [])
  let now_ms = now.monotonic_ms
  let #(cast, unlimited) = limiters_reconciled(cast:, now_ms:)
  let #(cast, dismounted) = rides_reconciled(cast:, caster:, now_ms:)
  let #(cast, ended) =
    persistence_ended(
      cast:,
      caster:,
      now_ms:,
      place_of:,
      done: list.append(unlimited, dismounted),
    )
  let #(cast, effects) =
    released(taken: #(cast, ended), caster:, now_ms:)
    |> continued(caster:, now_ms:)
  // A press the end let start, or a repeat of a held key, starts a cast whose own
  // persistence may already fail.
  let #(cast, more) =
    persistence_ended(
      cast:,
      caster: cast_cost.after_payments(caster:, effects:),
      now_ms:,
      place_of:,
      done: [],
    )
  let #(cast, thrown) = rides_reconciled(cast:, caster:, now_ms:)
  #(cast, list.flatten([effects, more, thrown]))
}

/// The casts that fail their persistence ended one at a time, the lowest cast id first,
/// until none fails.
fn persistence_ended(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  place_of place_of: fn(Int) -> Result(Place, Nil),
  done done: List(Effect),
) -> #(State, List(Effect)) {
  let subject = cast_tick.subject_of(cast:, caster:)
  let #(cast, logs, failing) =
    cast_persist.first_failing_persistence(
      cast:,
      caster:,
      subject:,
      holders: cast_state.holders(cast:),
      place_of:,
      logs: [],
    )
  case failing {
    None -> {
      let removals = cast_persist.units_off(cast:, caster:, subject:)
      case removals {
        [] -> #(cast, list.append(done, logs))
        [_, ..] -> {
          let #(cast, removed) =
            cast_proc.apply_removals(cast:, removals:, now_ms:)
          persistence_ended(
            cast:,
            caster:,
            now_ms:,
            place_of:,
            done: list.flatten([done, logs, removed]),
          )
        }
      }
    }
    Some(#(cast_id, result)) -> {
      let #(cast, ended) =
        persistence_end(cast:, caster:, now_ms:, cast_id:, result:)
      persistence_ended(
        cast:,
        caster:,
        now_ms:,
        place_of:,
        done: list.flatten([done, logs, ended]),
      )
    }
  }
}

/// A cast whose persistence failed ends as a death ends one cast: 0x7f9 with the
/// result, then the end of a live cast (`live_ended`) or of a lingering one
/// (`lingering_ended`).
fn persistence_end(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  cast_id cast_id: Int,
  result result: cast_result.CastResult,
) -> #(State, List(Effect)) {
  let failure =
    cast_persist.failed_effect(cast_id:, result:, unit_id: caster.unit_id)
  case dict.get(cast.casts, cast_id), dict.get(cast.lingering, cast_id) {
    Ok(live), _ -> {
      let #(cast, ended) = live_ended(cast:, cast_id:, live:, now_ms:)
      #(cast, [failure, ..ended])
    }
    Error(Nil), Ok(lingering) -> {
      let #(cast, ended) = lingering_ended(cast:, cast_id:, lingering:)
      #(cast, [failure, ..ended])
    }
    Error(Nil), Error(Nil) -> #(cast, [])
  }
}

/// A live cast ends before its go or while it holds, as a death ends one cast: its press,
/// go, finish, tick and NodesEnd timers are cancelled, its property modifiers, procs and
/// cooldown effects and its effects on other units end, and an open threshold it is the base
/// cast of closes as a 0x801 closes it; otherwise `finish` ends it with its 0x7fe to the
/// caster and the map.
fn live_ended(
  cast cast: State,
  cast_id cast_id: Int,
  live live: Live,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, cancels) = cast_press.stop_pending(cast:, cast_id:)
  let #(cast, ticks) = cast_tick.ticks_all_dropped(cast:, cast_id:)
  let #(cast, ended) =
    nodes_and_effects_ended(
      cast:,
      cast_id:,
      spell: live.spell,
      nodes: live.nodes,
    )
  let #(cast, finished) = case cast_press.open_charge_of(cast:, cast_id:) {
    Some(threshold) ->
      close_threshold(cast:, ability: threshold.ability, now_ms:)
    None -> finish(cast:, cast_id:, live:, now_ms:)
  }
  #(cast, list.flatten([cancels, ticks, ended, finished]))
}

/// What a cast that ends early shares whether it is live or lingering: its NodesEnd timer is
/// cancelled, its property modifiers, procs and cooldown effects end, and its effects on
/// other units end with them.
fn nodes_and_effects_ended(
  cast cast: State,
  cast_id cast_id: Int,
  spell spell: Spell,
  nodes nodes: Dict(Int, lasting.Node),
) -> #(State, List(Effect)) {
  let #(cast, nodes_end) = cast_tick.cancel_nodes_end(cast:, cast_id:)
  let #(cast, fielded) = cast_field.over(cast:, cast_id:)
  let #(cast, ended) = cast_proc.effects_ended(cast:, cast_id:, spell:)
  let #(cast, on_units) = cast_control.all_units_ended(cast:, cast_id:)
  #(
    cast,
    list.flatten([
      nodes_end,
      fielded,
      ended,
      on_units,
      cast_control.until_removed_ended(cast_id:, nodes: dict.to_list(nodes)),
    ]),
  )
}

/// A lingering cast ends before its nodes' time: its ticks stop, its timers are cancelled,
/// its effects end and its nodes with them, and its 0x7fe goes to the caster and the map.
fn lingering_ended(
  cast cast: State,
  cast_id cast_id: Int,
  lingering lingering: Lingering,
) -> #(State, List(Effect)) {
  let #(cast, ticks) = cast_tick.ticks_all_dropped(cast:, cast_id:)
  let cast = State(..cast, lingering: dict.delete(cast.lingering, cast_id))
  let #(cast, ended) =
    nodes_and_effects_ended(
      cast:,
      cast_id:,
      spell: lingering.spell,
      nodes: lingering.nodes,
    )
  #(
    cast_proc.standing_cleared(cast:, cast_id:),
    list.flatten([
      ticks,
      ended,
      cast_tick.finished_effects(cast_id:),
    ]),
  )
}

/// The activate cast `cast_id` is stopped by the move the activation made: the client's
/// 0x83c stops the cast it is making (`opcode.0x83c`), so a cast of the activation that
/// lingers for a row of its own (the projectors' hologram, Spell4Effects 227425) ends
/// with its 0x7fe, written before the move, and writes nothing at its nodes' end. A cast
/// that has ended or is not lingering changes nothing.
pub fn activation_stopped(
  cast cast: State,
  cast_id cast_id: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.lingering, cast_id) {
    Ok(lingering) -> lingering_ended(cast:, cast_id:, lingering:)
    Error(Nil) -> #(cast, [])
  }
}

/// The caster's current cast stops because the server placed the caster: the client's 0x83c
/// stops the cast it is making (`opcode.0x83c`), so the cast ends as one the client cancels
/// does (`cancelling`), with its 0x7fe written before the placement. A press that waited
/// for the cast to clear is dropped, since a cast it started would run on the server and
/// be stopped on the client by the 0x83c; so is the hold of a key, which would start the
/// ability again. A caster with no current cast changes nothing.
pub fn stopped_by_placement(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
) -> #(State, List(Effect)) {
  case cast.current {
    None -> #(cast, [])
    Some(cast_id) -> {
      let cancel =
        CancelCast(cast_id:, reason: cast_result.from_value(6), cancelled: 1)
      use <- settled(cast:, fired: False, own: [])
      let #(unheld, stopped) = cast_press.stop_holding(cast:)
      let #(cast, ended) =
        cancelling(
          cast: dropped_while_waiting(cast: unheld),
          cancel:,
          caster:,
          now_ms: now.monotonic_ms,
        )
      #(cast, list.append(stopped, ended))
    }
  }
}

/// The state without a press that waits for the current cast to clear; a press that
/// waits for a cooldown stays.
fn dropped_while_waiting(cast cast: State) -> State {
  case cast.held {
    Some(Held(until: CastClears, ..)) -> State(..cast, held: None)
    Some(Held(until: CooldownEnds, ..)) | None -> cast
  }
}

/// The player's standing spells become the wanted ones, in the order given: the spells a
/// source holds for the player while it lasts, the class's innate and start passives first, then the spells of
/// the worn items, their runes and rune sets, then those of the AMPs the player holds, which
/// come from no item. A standing cast is told by its spell and what it is pressed from
/// (`Standing`), so the same spell at another level is another cast.
/// Each standing spell no longer wanted ends first, the lowest cast id first, with its
/// 0x7fe to the caster and the map, and its endless children with it (`standing_ended`).
/// Then each wanted spell that does not stand starts as a cast of the player's own with
/// its caster as root, no parent and its primary target, written as 0x7ff with no 0x7fd,
/// which runs no check of the caster and starts no global cooldown (`Passive`); the 0x7ff
/// tells the item's level, and the cast's children read the item's value. It starts at
/// each join, alive or dead. A spell wanted twice from one item starts once, and a list
/// equal to what stands changes and writes nothing.
/// The caster's stealth change is written and recorded as any input's is (`settled`), so
/// ending a standing spell that holds a stealth source leaves stealth as a cast's end does.
pub fn standing_changed(
  cast cast: State,
  caster caster: Caster,
  wanted wanted: List(Standing),
  now now: Now,
) -> #(State, List(Effect)) {
  use <- settled(cast:, fired: False, own: [])
  let now_ms = now.monotonic_ms
  let wanted_keys =
    set.from_list(list.map(wanted, fn(standing) { standing_key_of(standing:) }))
  let #(cast, ended) =
    dict.to_list(cast.standing)
    |> list.filter(fn(entry) { !set.contains(wanted_keys, entry.1) })
    |> folded_by_cast_id(cast:, step: fn(cast, entry) {
      standing_ended(cast:, cast_id: entry.0, key: entry.1, now_ms:)
    })
  let #(_, starting) =
    list.fold(
      wanted,
      #(set.from_list(dict.values(cast.standing)), []),
      fn(so_far, standing) {
        let #(known, starting) = so_far
        let key = standing_key_of(standing:)
        case set.contains(known, key) {
          True -> #(known, starting)
          False -> #(set.insert(known, key), list.append(starting, [standing]))
        }
      },
    )
  list.fold(starting, #(cast, ended), fn(so_far, standing) {
    let #(cast, effects) = so_far
    let Standing(spell:, from:) = standing
    let #(cast, started) =
      start(
        cast:,
        caster:,
        now_ms:,
        spell:,
        root: spell.spell4_id,
        parent: None,
        primary_target: caster.unit_id,
        client_cast_id: None,
        role: Passive(from:),
        spent: None,
        reserved: [],
        spending: None,
        placed: None,
      )
    #(cast, list.append(effects, started))
  })
}

fn standing_key_of(standing standing: Standing) -> StandingKey {
  StandingKey(spell4_id: standing.spell.spell4_id.value, from: standing.from)
}

/// The standing spells a source wants that the plans leave out, each logged once as a
/// warning in the cast's `logged` set, which a new cast state (the next join) starts empty:
/// a spell is named once for the player's stay in the world, however often its source asks.
pub fn standing_unbuilt(
  cast cast: State,
  spell4_ids spell4_ids: List(Int),
) -> #(State, List(Effect)) {
  list.fold(spell4_ids, #(cast, []), fn(so_far, spell4_id) {
    let #(cast, effects) = so_far
    let #(cast, logs) =
      cast_state.logged_once(
        cast:,
        key: UnbuiltStandingSpell(spell4_id:),
        log: fn() {
          Log(
            level: LogWarning,
            text: "the standing spell with Spell4 "
              <> int.to_string(spell4_id)
              <> " is in no plan, so it is not started",
          )
        },
      )
    #(cast, list.append(effects, logs))
  })
}

/// A standing spell's cast ends because its spell is no longer wanted. A lingering cast
/// ends as a node taken off does (`lingering_ended`); a cast still live, before its go, as
/// a persistence failure ends one (`live_ended`) but for the 0x7f9. A child the cast was
/// about to start does not start: that is the server's choice, since the source that wanted
/// the cast is gone, and no rule of the client's. A cast the state no longer holds is only
/// forgotten. Then each child that nothing else would end ends the same way, unless another
/// standing cast of the spell is left (`cast_proc.standing_children_ending`): the client ends
/// no node on time (`cast.target_node_end`).
fn standing_ended(
  cast cast: State,
  cast_id cast_id: Int,
  key key: StandingKey,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, ended) = case cast_ended_by_id(cast:, cast_id:, now_ms:) {
    Ok(ended) -> ended
    Error(Nil) -> #(cast_proc.standing_cleared(cast:, cast_id:), [])
  }
  let #(cast, cancels) =
    cast_proc.standing_timers_cancelled(cast:, cast_id:, key:)
  let #(cast, children) =
    casts_ended(
      cast:,
      cast_ids: cast_proc.standing_children_ending(cast:, key:),
      now_ms:,
    )
  #(cast, list.flatten([ended, cancels, children]))
}

/// Each of the casts ends early (`cast_ended_by_id`), the lowest cast id first; one the state
/// does not hold changes nothing.
fn casts_ended(
  cast cast: State,
  cast_ids cast_ids: List(Int),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  list.map(cast_ids, fn(cast_id) { #(cast_id, Nil) })
  |> folded_by_cast_id(cast:, step: fn(cast, entry) {
    case cast_ended_by_id(cast:, cast_id: entry.0, now_ms:) {
      Ok(ended) -> ended
      Error(Nil) -> #(cast, [])
    }
  })
}

/// The cast `cast_id` ends early, live as `live_ended` ends it or lingering as `lingering_ended`
/// does; a live one first when the state holds both. `Error` when the state holds neither.
fn cast_ended_by_id(
  cast cast: State,
  cast_id cast_id: Int,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Nil) {
  case dict.get(cast.casts, cast_id), dict.get(cast.lingering, cast_id) {
    Ok(live), _ -> Ok(live_ended(cast:, cast_id:, live:, now_ms:))
    Error(Nil), Ok(lingering) ->
      Ok(lingering_ended(cast:, cast_id:, lingering:))
    Error(Nil), Error(Nil) -> Error(Nil)
  }
}

/// What `step` does for each entry, the lowest cast id first, each step taking the state the
/// one before left, and the effects in that order.
fn folded_by_cast_id(
  entries entries: List(#(Int, entry)),
  cast cast: State,
  step step: fn(State, #(Int, entry)) -> #(State, List(Effect)),
) -> #(State, List(Effect)) {
  list.sort(entries, fn(first, second) { int.compare(first.0, second.0) })
  |> list.fold(#(cast, []), fn(so_far, entry) {
    let #(cast, effects) = so_far
    let #(cast, more) = step(cast, entry)
    #(cast, list.append(effects, more))
  })
}

/// A tier of the Level Up spell, which the client's 0x07A5 asks for (genesis_prime/unit/spell/level_up),
/// starts: a cast of the player's own with its caster as root, no parent and its primary target,
/// written as 0x7ff with no 0x7fd, and its go at once (its cast time is 0). It starts no global
/// cooldown (the spell's global cooldown kind is 3) and touches no threshold; the go lists the
/// caster's full-screen row with the life 0, which the client turns into the row's own, and the
/// cast lingers until its node's time is over (`spell.level_up.cast`). The server's own cast of
/// Spell4 80529 (genesis_prime/shared/spell/sprint) starts the same way: its lasting node raises
/// the caster's property 100 by 0.5 (`sprint.spell_effects`) and never ends by time.
pub fn level_up_started(
  cast cast: State,
  caster caster: Caster,
  spell spell: Spell,
  now now: Now,
) -> #(State, List(Effect)) {
  own_cast_started(cast:, caster:, spell:, now:, reserved: [])
}

/// The buff of a rented mount: a cast of the player's own, as the server's other starts, whose
/// node lasts `left_ms` in place of the row's durationTime. The player pressed nothing, so the
/// server's global cooldown is as it was (the server's choice). The client starts its own at
/// the 0x7ff of its player's spell (`0x14046afc0`).
pub fn lent_started(
  cast cast: State,
  caster caster: Caster,
  spell spell: Spell,
  left_ms left_ms: Int,
  now now: Now,
) -> #(State, List(Effect)) {
  let spell = spell_plan.lasting_for(spell:, duration_ms: left_ms)
  let global_ends = cast.global_cooldown_ends_ms
  let #(cast, effects) =
    own_cast_started(cast:, caster:, spell:, now:, reserved: [])
  #(State(..cast, global_cooldown_ends_ms: global_ends), effects)
}

/// The press of a message that names no client cast id: the combat sprint's, which the client's
/// key frame 0x17E 1 in combat asks for, and a vanity pet's, which its 0x82f asks for
/// (`pet_asked`). The press check of any press (`press.verdict`: dead, a running cast, the
/// caster's held states, the cooldowns, the caster requirements and the costs) and then the cast
/// of the spell as the server's own start (`level_up_started`), whose go pays what the check
/// reserved: the sprint's 25 of slot 0. A press the check holds for a moment (a cooldown or a
/// cast about to end) is refused as `press_checked` refuses it, since neither message is sent
/// again by itself. The sprint's TargetCast prerequisite 35864 (type 56, comparison 2, value 12)
/// is checked on the player's own unit, which the client's key frame passes as both units: a
/// player held under Disable is refused.
pub fn unnumbered_press(
  cast cast: State,
  caster caster: Caster,
  spell spell: Spell,
  now now: Now,
) -> Result(#(State, List(Effect)), PressRefusal) {
  case
    cast_press.verdict(
      cast:,
      caster:,
      spell:,
      now_ms: now.monotonic_ms,
      is_release: False,
      target_subject: None,
      level_refusal: None,
    )
  {
    Accept(paid:) ->
      Ok(own_cast_started(cast:, caster:, spell:, now:, reserved: paid.payments))
    Refuse(result:) -> Error(PressRefused(result:))
    Hold(..) -> Error(PressRefused(result: cast_result.SpellGlobalCooldown))
    HoldForCast -> Error(PressRefused(result: cast_result.SpellAlreadyCasting))
    NotBuilt(result:, why:) -> Error(PressNotBuilt(result:, why:))
  }
}

/// A cast of the player's own that no press asked for, with the points its go pays.
fn own_cast_started(
  cast cast: State,
  caster caster: Caster,
  spell spell: Spell,
  now now: Now,
  reserved reserved: List(Payment),
) -> #(State, List(Effect)) {
  start(
    cast:,
    caster:,
    now_ms: now.monotonic_ms,
    spell:,
    root: spell.spell4_id,
    parent: None,
    primary_target: caster.unit_id,
    client_cast_id: None,
    role: Child(
      counted_with: WithNothing,
      from: None,
      named_player: None,
      named_creature: None,
      fired: False,
    ),
    spent: None,
    reserved:,
    spending: None,
    placed: None,
  )
}

/// The ids of the casts of this spell the caster holds, live or lingering.
fn spell_cast_ids(cast cast: State, spell spell: Spell) -> List(Int) {
  let live =
    dict.filter(cast.casts, fn(_, live) {
      live.spell.spell4_id == spell.spell4_id
    })
  let lingering =
    dict.filter(cast.lingering, fn(_, lingering) {
      lingering.spell.spell4_id == spell.spell4_id
    })
  list.append(dict.keys(live), dict.keys(lingering))
  |> list.unique
}

/// Whether the caster holds a cast of this spell, live or lingering.
pub fn spell_stands(cast cast: State, spell spell: Spell) -> Bool {
  spell_cast_ids(cast:, spell:) != []
}

/// The server's own casts of this spell end, live or lingering, each as an early end does: the
/// 0x7fe to the caster and the map, and the property change taken off. A caster with none
/// changes nothing, so the end may be asked for twice.
pub fn sprint_ended(
  cast cast: State,
  spell spell: Spell,
  now now: Now,
) -> #(State, List(Effect)) {
  casts_ended(
    cast:,
    cast_ids: spell_cast_ids(cast:, spell:),
    now_ms: now.monotonic_ms,
  )
}

/// The caster's casts, press, hold, thresholds and timers ended by its death.
fn all_ended(cast cast: State, now now: Now) -> #(State, List(Effect)) {
  let #(cast, aside) = cast_proc.standing_set_aside(cast:)
  let #(aside, fires_dropped) = cast_proc.proc_fires_dropped(aside:)
  // The live casts' nodes go with their finish; the lingering casts' are told by
  // `cast_tick.left`.
  let states =
    dict.to_list(cast.casts)
    |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
    |> list.flat_map(fn(entry) {
      cast_control.until_removed_ended(
        cast_id: entry.0,
        nodes: dict.to_list({ entry.1 }.nodes),
      )
    })
  let #(cast, ended) =
    dict.to_list(cast.casts)
    |> folded_by_cast_id(cast:, step: fn(cast, entry) {
      let #(cast, cancels) = cast_press.stop_pending(cast:, cast_id: entry.0)
      let #(cast, more) =
        finish(cast:, cast_id: entry.0, live: entry.1, now_ms: now.monotonic_ms)
      #(cast, list.append(cancels, more))
    })
  // A lingering cast ends with its 0x7fe when its caster dies: the server's choice,
  // since the client has no path that ends a buff on a unit's death
  // (`cast.target_node_end`).
  let lingering_finished =
    dict.to_list(cast.lingering)
    |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
    |> list.flat_map(fn(entry) { cast_tick.finished_effects(cast_id: entry.0) })
  let modifiers_ended = cast_proc.modifiers_pending(cast:)
  // The go applied a QuestAdvanceObjective row already; its delay only holds the count back, so
  // the caster's death leaves its timer (a server choice). A recharge step is the player's,
  // not a cast's, and also stays, as does a drain that waits for its delay, whose hit was dealt
  // and is still to be shown.
  let surviving_timers =
    dict.filter(cast.timers, fn(_, due) { cast_state.survives_death(due:) })
  let #(cast, cancelled) = cast_tick.left(cast:)
  let cast = State(..cast, timers: dict.merge(cast.timers, surviving_timers))
  #(
    cast_proc.standing_restored(cast:, aside:),
    list.flatten([
      fires_dropped,
      states,
      ended,
      lingering_finished,
      modifiers_ended,
      cast_state.without_cancels(effects: cancelled, of: surviving_timers),
    ]),
  )
}

/// A creature's blow reached the caster, landed or deflected (genesis_prime/unit/life/player_life
/// `BlowTaken`). Each cast that holds a stealth source damage breaks loses its node on the
/// caster when the blow lowered its absorbs, shield or health, as a type 80 removal takes it
/// off, and the input ends with `StealthChanged` when the caster is no longer stealthed; a
/// deflect, or a landed blow that lowered nothing, breaks none. A source kept on damage
/// stays (`Spell4Effects.effectType.83`: dataBits02). The blow's events are pending for the
/// procs of blows taken (`cast_proc.blow_events`).
pub fn blow_taken(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  blow blow: cast_proc.BlowTaken,
) -> #(State, List(Effect)) {
  after_blow(
    cast:,
    caster:,
    now:,
    events: cast_proc.blow_events(blow:),
    lowered: cast_proc.lowers(blow:),
  )
}

/// A creature's blow on the caster whose attack spell the tables could not give the groups
/// and school of: it raises no events for the procs, and breaks stealth as `blow_taken`
/// does. `lowered` says the blow lowered the absorbs, the shield or the health.
pub fn blow_taken_without_spell(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  lowered lowered: Bool,
) -> #(State, List(Effect)) {
  after_blow(cast:, caster:, now:, events: [], lowered:)
}

/// The stealth and ride rules of a blow taken, shared by both: only a blow that lowered
/// something breaks the sources damage breaks, and is a hit to the ride rule.
fn after_blow(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  events events: List(proc_event.Event),
  lowered lowered: Bool,
) -> #(State, List(Effect)) {
  use <- settled(cast:, fired: False, own: events)
  let now_ms = now.monotonic_ms
  case lowered {
    True -> {
      let #(cast, broken) = cast_proc.broken_by_damage(cast:, caster:, now_ms:)
      let #(cast, thrown) = ride_applied(cast:, input: ride.HitTaken, now_ms:)
      #(cast, list.append(broken, thrown))
    }
    False -> #(cast, [])
  }
}

/// A cast of the spell starts: its id, the start written to the caster (0x7fd for
/// a press, 0x7ff for a child) and told to the map, the global cooldown, the
/// threshold's message and timers when the cast opens or moves one, the timer of
/// each later go and of a channel's finish, and the first go at once when it has
/// no wait.
fn start(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  spell spell: Spell,
  root root: Spell4Id,
  parent parent: Option(Spell4Id),
  primary_target primary_target: Int,
  client_cast_id client_cast_id: Option(Int),
  role role: Role,
  spent spent: Option(Int),
  reserved reserved: List(Payment),
  spending spending: Option(#(Spell4BaseId, Charges)),
  placed placed: Option(Place),
) -> #(State, List(Effect)) {
  let id = cast_state.next_cast_id(cast:, caster:)
  let place = place_of(placed:, caster:)
  let go_times = spell_plan.go_times_ms(spell:)
  let gos =
    list.index_map(go_times, fn(wait_ms, phase) {
      #(wait_ms, Go(cast_id: id, phase:))
    })
    |> list.filter(fn(go) { go.0 > 0 })
  let finishing = case spell_plan.finish_after_ms(spell:) {
    Some(wait_ms) -> [#(wait_ms, Finish(cast_id: id))]
    None -> []
  }
  let #(cast, timer_effects) =
    list.fold(list.append(gos, finishing), #(cast, []), fn(so_far, wait) {
      let #(cast, effects) = so_far
      let #(cast, _, start) =
        cast_state.armed(cast:, due: wait.1, after_ms: wait.0)
      #(cast, list.append(effects, [start]))
    })
  let pressed = case role {
    Shortcut(from:, ..) -> Some(from)
    Child(from:, ..) -> from
    Passive(from:) -> from
    Base(ability:, ..) ->
      case ability.spell4_base_id.value {
        base if base == recall_spells.recall_item_base ->
          Some(Recall(action: recall_action.RecallBind))
        base if base == recall_spells.house_item_base ->
          Some(Recall(action: recall_action.RecallHouse))
        base if base == recall_spells.escape_item_base -> Some(Escape)
        _ -> None
      }
    Stage(..) | Activation(..) -> None
  }
  let start_message =
    cast_frame.started_message(
      id:,
      spell:,
      root:,
      parent:,
      primary_target:,
      caster:,
      place:,
      activating: case role {
        Activation(activating: Activating(by_item: False, ..), ..) -> True
        Activation(activating: Activating(by_item: True, ..), ..) -> False
        Child(..) | Base(..) | Stage(..) | Passive(..) | Shortcut(..) -> False
      },
      caster_item_level: case pressed {
        Some(Item(item_level:, ..)) -> item_level
        Some(QuestButton)
        | Some(Recall(..))
        | Some(Escape)
        | Some(Craft(..))
        | Some(GridFinish(..))
        | Some(RapidTransport(..))
        | Some(GoTo(..))
        | None -> 0
      },
    )
  let #(named_player, named_creature) = case role {
    Base(..) if primary_target != caster.unit_id ->
      case dict.has_key(caster.players_in_sight, primary_target) {
        True -> #(Some(primary_target), None)
        False -> #(None, Some(primary_target))
      }
    Child(named_player:, named_creature:, ..) -> #(named_player, named_creature)
    Base(..) | Stage(..) | Passive(..) | Activation(..) | Shortcut(..) -> #(
      None,
      None,
    )
  }
  let live =
    Live(
      spell:,
      spent:,
      reserved:,
      root:,
      parent:,
      primary_target:,
      named_player:,
      named_creature:,
      started_at: area.pose_of(place:),
      placed:,
      gone: 0,
      started_ms: now_ms,
      stage_of: case role {
        Stage(ability:, ..) -> Some(ability)
        _ -> None
      },
      closes_threshold: cast_press.closes_threshold(role:),
      nodes: dict.new(),
      ticking: dict.new(),
      activation: case role {
        Activation(activating:, ..) -> Some(activating)
        _ -> None
      },
      interaction: case role {
        Activation(interaction:, ..) | Shortcut(interaction:, ..) -> interaction
        Child(..) | Base(..) | Stage(..) | Passive(..) -> NoInteraction
      },
      pressed:,
      aimed: case role {
        Shortcut(aimed:, ..) -> aimed
        _ -> None
      },
      counted_with: case role {
        Activation(activating:, ..) -> activation_counted_with(activating:)
        Shortcut(from: QuestButton, aimed:, ..) ->
          WithCast(spell4_id: spell.spell4_id.value, target: aimed)
        Shortcut(from: Item(..), ..)
        | Shortcut(from: Recall(..), ..)
        | Shortcut(from: Escape, ..)
        | Shortcut(from: Craft(..), ..)
        | Shortcut(from: GridFinish(..), ..)
        | Shortcut(from: RapidTransport(..), ..)
        | Shortcut(from: GoTo(..), ..) -> WithNothing
        Child(counted_with:, ..) -> counted_with
        Base(..) | Stage(..) | Passive(..) -> WithNothing
      },
      rows_applied_once: set.new(),
      allies_started: set.new(),
      finish_due: False,
      goes_asked: 0,
      lands_spell: cast_proc.role_lands_spell(role:),
      fired: case role {
        Child(fired:, ..) -> fired
        Base(..) | Stage(..) | Passive(..) | Activation(..) | Shortcut(..) ->
          False
      },
    )
  let global_ends = case role, spell.global_cooldown.starts_for_ms {
    Passive(..), _ -> cast.global_cooldown_ends_ms
    Child(..), Some(wait_ms)
    | Base(..), Some(wait_ms)
    | Stage(..), Some(wait_ms)
    | Activation(..), Some(wait_ms)
    | Shortcut(..), Some(wait_ms)
    -> Some(now_ms + wait_ms)
    Child(..), None
    | Base(..), None
    | Stage(..), None
    | Activation(..), None
    | Shortcut(..), None
    -> cast.global_cooldown_ends_ms
  }
  let cast =
    State(
      ..cast,
      presses: cast.presses + 1,
      global_cooldown_ends_ms: global_ends,
      casts: dict.insert(cast.casts, id, live),
      pending: case role {
        Base(..) | Stage(..) ->
          list.append(cast.pending, [
            proc_event.Event(
              trigger: spell_plan.UsesAbility,
              other_unit: None,
              spell: Some(cast_proc.event_spell(spell:)),
              holder: None,
            ),
          ])
        Child(..) | Passive(..) | Activation(..) | Shortcut(..) -> cast.pending
      },
      standing: case role {
        Passive(from:) ->
          dict.insert(
            cast.standing,
            id,
            StandingKey(spell4_id: spell.spell4_id.value, from:),
          )
        Child(..) | Base(..) | Stage(..) | Activation(..) | Shortcut(..) ->
          cast.standing
      },
      current: case
        role,
        spell_plan.shows_cast_bar(spell:, pressed: root == spell.spell4_id)
      {
        Passive(..), _ -> cast.current
        Child(..), True
        | Base(..), True
        | Stage(..), True
        | Activation(..), True
        | Shortcut(..), True
        -> Some(id)
        Child(..), False
        | Base(..), False
        | Stage(..), False
        | Activation(..), False
        | Shortcut(..), False
        -> cast.current
      },
    )
  let to_caster = case client_cast_id {
    Some(client_cast_id) ->
      cast_frame.confirmed_frame(client_cast_id:, start: start_message)
    None -> cast_frame.started_frame(start: start_message)
  }
  let told = [Broadcast(news: unit_news.CastStarted(start: start_message))]
  let #(cast, threshold_effects) = threshold_step(cast:, role:, cast_id: id)
  let #(cast, dropped_effects) = cast_press.controls_dropped(cast:, spell:)
  let opening =
    list.flatten([
      dropped_effects,
      [Send(frame: to_caster)],
      told,
      threshold_effects,
      timer_effects,
    ])
  let #(cast, charged) = charge_spent(cast:, caster:, spending:)
  let opening = list.append(opening, charged)
  case go_times {
    [0, ..] -> {
      let #(cast, going) = asked(cast:, caster:, now_ms:, cast_id: id, phase: 0)
      #(cast, list.append(opening, going))
    }
    _ -> #(cast, opening)
  }
}

/// The threshold's part of a cast's start: the ability's own spell opens one
/// (0x816, with its time or its charge timer), and a tap that is not the last
/// moves the index of a RapidTap one (0x817).
fn threshold_step(
  cast cast: State,
  role role: Role,
  cast_id cast_id: Int,
) -> #(State, List(Effect)) {
  case role {
    Child(..) | Passive(..) | Activation(..) | Shortcut(..) -> #(cast, [])
    Base(ability:, bag_spell:) ->
      case spell_plan.opens_threshold(spell: ability) {
        True -> open_threshold(cast:, ability:, bag_spell:, cast_id:)
        False -> #(cast, [])
      }
    Stage(ability:, index:) ->
      case dict.get(cast.thresholds, ability.spell4_id.value) {
        Error(Nil) -> #(cast, [])
        Ok(threshold) -> {
          let next = index + 1
          case
            ability.method == spell_plan.RapidTap
            && next < list.length(ability.stages)
          {
            True -> #(
              State(
                ..cast,
                thresholds: dict.insert(
                  cast.thresholds,
                  ability.spell4_id.value,
                  Threshold(..threshold, index: next),
                ),
              ),
              [
                Send(frame: cast_frame.index_frame(
                  spell4_id: ability.spell4_id,
                  index: next,
                )),
              ],
            )
            False -> #(cast, [])
          }
        }
      }
  }
}

/// The ability's first press opens its threshold at index 0: 0x816 with the base
/// cast's id, and the timer of its time (RapidTap) or of its first charge level
/// (ChargeRelease).
fn open_threshold(
  cast cast: State,
  ability ability: Spell,
  bag_spell bag_spell: Spell4Id,
  cast_id cast_id: Int,
) -> #(State, List(Effect)) {
  let cast =
    State(
      ..cast,
      thresholds: dict.insert(
        cast.thresholds,
        ability.spell4_id.value,
        Threshold(ability:, bag_spell:, index: 0, cast_id:),
      ),
    )
  let opened =
    Send(frame: cast_frame.opened_frame(
      spell4_id: ability.spell4_id,
      bag_spell:,
      cast_id:,
    ))
  case ability.method {
    spell_plan.RapidTap -> {
      let #(cast, _, start) =
        cast_state.armed(
          cast:,
          due: WindowEnd(spell4_id: ability.spell4_id.value),
          after_ms: ability.threshold_ms,
        )
      #(cast, [opened, start])
    }
    spell_plan.ChargeRelease -> {
      let #(cast, waiting) = charge_timer(cast:, ability:, level: 1)
      #(cast, [opened, ..waiting])
    }
    spell_plan.Normal
    | spell_plan.Channeled
    | spell_plan.PressHold
    | spell_plan.ChanneledField
    | spell_plan.ClientSideInteraction
    | spell_plan.Multiphase
    | spell_plan.Transactional
    | spell_plan.OtherMethod(..) -> #(cast, [opened])
  }
}

/// The timer of the charge level `level`, after the row's thresholdDuration, when
/// the ability has that row.
fn charge_timer(
  cast cast: State,
  ability ability: Spell,
  level level: Int,
) -> #(State, List(Effect)) {
  case list.drop(ability.stages, level) |> list.first {
    Error(Nil) -> #(cast, [])
    Ok(stage) -> {
      let #(cast, _, start) =
        cast_state.armed(
          cast:,
          due: ChargeLevel(spell4_id: ability.spell4_id.value, level:),
          after_ms: stage.duration_ms,
        )
      #(cast, [start])
    }
  }
}

/// The charge reaches `level`: 0x817, and the timer of the next level.
fn charge_level_reached(
  cast cast: State,
  spell4_id spell4_id: Int,
  level level: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.thresholds, spell4_id) {
    Error(Nil) -> #(cast, [])
    Ok(threshold) -> {
      let cast =
        State(
          ..cast,
          thresholds: dict.insert(
            cast.thresholds,
            spell4_id,
            Threshold(..threshold, index: level),
          ),
        )
      let #(cast, waiting) =
        charge_timer(cast:, ability: threshold.ability, level: level + 1)
      #(cast, [
        Send(frame: cast_frame.index_frame(
          spell4_id: threshold.ability.spell4_id,
          index: level,
        )),
        ..waiting
      ])
    }
  }
}

/// A RapidTap threshold's time ran out: the client closes it by itself, so the
/// server writes nothing, closes its own and starts the ability's cooldown
/// (`opcode.0x816`).
fn window_ended(
  cast cast: State,
  spell4_id spell4_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.thresholds, spell4_id) {
    Error(Nil) -> #(cast, [])
    Ok(threshold) -> #(
      start_cooldown(
        cast: State(..cast, thresholds: dict.delete(cast.thresholds, spell4_id)),
        spell: threshold.ability,
        now_ms:,
      ),
      [],
    )
  }
}

/// A cast of an ability that uses charges spends one of them: the number held is told and
/// the recharge step starts (`ability_charges.spend`). The cast's start tells it before its
/// first go is asked, so a go that gives charges to the same ability meets the spent count
/// and the client's last number is the one the server holds.
fn charge_spent(
  cast cast: State,
  caster caster: Caster,
  spending spending: Option(#(Spell4BaseId, Charges)),
) -> #(State, List(Effect)) {
  case spending {
    None -> #(cast, [])
    Some(#(base, charges)) -> {
      let #(book, effects) =
        ability_charges.spend(book: cast.charges, base:, charges:)
      charge_effects(cast: State(..cast, charges: book), caster:, effects:)
    }
  }
}

/// The number held of each ability of the player's book that uses charges is told, and a
/// recharge step starts for each below its most that has none (`ability_charges.resume`).
pub fn charges_told(
  cast cast: State,
  caster caster: Caster,
) -> #(State, List(Effect)) {
  list.fold(caster.book, #(cast, []), fn(so_far, base) {
    let #(cast, written) = so_far
    case caster.charges_of(base) {
      Some(charges) if charges.most > 0 -> {
        let #(book, effects) =
          ability_charges.resume(book: cast.charges, base:, charges:)
        let #(cast, more) =
          charge_effects(cast: State(..cast, charges: book), caster:, effects:)
        #(cast, list.append(written, more))
      }
      Some(_) | None -> #(cast, written)
    }
  })
}

/// A recharge step of the ability `base` ends: the total is told and the next step starts
/// while the ability is below its most (`ability_charges.step_ended`), under the row of the
/// tier the player holds when the step ends, so a tier raised during a step gives the new
/// row's count and time. A row with no charge data ends the steps of the base
/// (`ability_charges.step_dropped`).
fn charge_step_ended(
  cast cast: State,
  caster caster: Caster,
  base base: Spell4BaseId,
) -> #(State, List(Effect)) {
  case caster.charges_of(base) {
    None -> #(
      State(
        ..cast,
        charges: ability_charges.step_dropped(book: cast.charges, base:),
      ),
      [],
    )
    Some(charges) -> {
      let #(book, effects) =
        ability_charges.step_ended(book: cast.charges, base:, charges:)
      charge_effects(cast: State(..cast, charges: book), caster:, effects:)
    }
  }
}

/// What the rule asks of the connection as the cast's effects: the 0x914 of a base the
/// ability book holds (the client drops one for any other), and the timer of a step.
fn charge_effects(
  cast cast: State,
  caster caster: Caster,
  effects effects: List(ability_charges.Effect),
) -> #(State, List(Effect)) {
  list.fold(effects, #(cast, []), fn(so_far, effect) {
    let #(cast, written) = so_far
    case effect {
      ability_charges.Tell(base:, held:) ->
        case list.contains(caster.book, base) {
          True -> #(
            cast,
            list.append(written, [cast_frame.charges_told(base:, held:)]),
          )
          False -> #(cast, written)
        }
      ability_charges.StartStep(base:, after_ms:) -> {
        let #(cast, _, start) =
          cast_state.armed(cast:, due: ChargeStep(base:), after_ms:)
        #(cast, list.append(written, [start]))
      }
      ability_charges.CancelStep(base: stopped) -> {
        let #(cast, cancels) =
          cast_state.cancel_timers(cast:, matching: fn(due) {
            due == ChargeStep(base: stopped)
          })
        #(cast, list.append(written, cancels))
      }
    }
  })
}

/// The ability's threshold closes: its timers are cancelled and 0x814 is sent. A
/// RapidTap one starts the ability's cooldown with the bit; a ChargeRelease one
/// ends its base cast with 0x7fe after the 0x814.
fn close_threshold(
  cast cast: State,
  ability ability: Spell,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let key = ability.spell4_id.value
  case dict.get(cast.thresholds, key) {
    Error(Nil) -> #(cast, [])
    Ok(threshold) -> {
      let #(cast, cancels) =
        cast_state.cancel_timers(cast:, matching: fn(due) {
          case due {
            WindowEnd(spell4_id:) | ChargeLevel(spell4_id:, ..) ->
              spell4_id == key
            Go(..)
            | Finish(..)
            | StartChild(..)
            | NodesEnd(..)
            | FieldLook(..)
            | StateEnd(..)
            | ModifierStart(..)
            | TargetModifierStart(..)
            | ForcedMoveStart(..)
            | PlayerChangeEnd(..)
            | ModifierEnd(..)
            | RestrictionEnd(..)
            | CooldownModifierStarts(..)
            | CooldownModifierEnds(..)
            | ProcDue(..)
            | QuestAdvanceDue(..)
            | DrainDue(..)
            | StartHeld
            | RepeatHeld
            | ChargeStep(..)
            | Tick(..) -> False
          }
        })
      let cast = State(..cast, thresholds: dict.delete(cast.thresholds, key))
      case ability.method {
        spell_plan.RapidTap -> #(
          start_cooldown(cast:, spell: ability, now_ms:),
          list.append(cancels, [
            Send(frame: cast_frame.closed_frame(
              spell4_id: ability.spell4_id,
              start_cooldowns: 1,
            )),
          ]),
        )
        spell_plan.ChargeRelease -> {
          let closed =
            Send(frame: cast_frame.closed_frame(
              spell4_id: ability.spell4_id,
              start_cooldowns: 0,
            ))
          let #(cast, ended) =
            end_base_cast(cast:, cast_id: threshold.cast_id, now_ms:)
          #(cast, list.flatten([cancels, [closed], ended]))
        }
        spell_plan.Normal
        | spell_plan.Channeled
        | spell_plan.PressHold
        | spell_plan.ChanneledField
        | spell_plan.ClientSideInteraction
        | spell_plan.Multiphase
        | spell_plan.Transactional
        | spell_plan.OtherMethod(..) -> #(cast, cancels)
      }
    }
  }
}

/// The base cast of a charge ends with its 0x7fe, when it is still live.
fn end_base_cast(
  cast cast: State,
  cast_id cast_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.casts, cast_id) {
    Ok(base) -> finish(cast:, cast_id:, live: base, now_ms:)
    Error(Nil) -> #(cast, [])
  }
}

/// The spell's own cooldown and each of its cooldown groups start now, unless the spell
/// has a cooldown running already (`cooldown.start`).
fn start_cooldown(
  cast cast: State,
  spell spell: Spell,
  now_ms now_ms: Int,
) -> State {
  State(
    ..cast,
    cooldowns: cooldown.start(
      book: cast.cooldowns,
      keys: cooldown.keys(
        spell4_id: spell.spell4_id,
        spell4_base_id: spell.spell4_base_id,
        spell_groups: spell.groups,
        cooldown_groups: spell.cooldown_groups,
      ),
      cooldown_ms: spell.cooldown_ms,
      now_ms:,
    ),
  )
}

/// The units the go's 0x7f4 names: the round's, less a creature whose node the ledger left out
/// and that has nothing left to list (no blow and no state), since a target info with no
/// effect info is what a node's buff shows (`opcode.0x7f4.first_start`).
fn struck_listed(
  struck struck: List(Struck),
  listed listed: List(#(Int, List(Listed))),
  node_left_out node_left_out: Dict(Int, strike_tell.NodeLeftOut),
) -> List(Struck) {
  list.filter(struck, fn(one) {
    case one {
      Hit(unit_id:, descriptions: [], ..) | Immune(unit_id:, ..) ->
        !{
          dict.has_key(node_left_out, unit_id)
          && result.is_error(list.key_find(listed, unit_id))
        }
      Hit(..) | Deflected(..) -> True
    }
  })
}

/// The 0x7fc of each cast result a creature's ledger refused the cast with, once for each
/// result, in unit id order, written after the go's 0x7f4 and so after the press's 0x7fd
/// (`opcode.0x7fc.timing`: the text shows and the cast stands). The cast id stands for the
/// client's cast id, which the live cast does not keep: a guess that the client matches the
/// refusal by it and shows the text either way. A node left out by a push before the round
/// closed shows nothing.
fn stack_refusals(
  cast_id cast_id: Int,
  spell4_id spell4_id: Spell4Id,
  node_left_out node_left_out: Dict(Int, strike_tell.NodeLeftOut),
) -> List(Effect) {
  dict.to_list(node_left_out)
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  |> list.filter_map(fn(entry) {
    case entry.1 {
      strike_tell.StackRefused(result) -> Ok(result)
      strike_tell.PushedBeforeClose -> Error(Nil)
    }
  })
  |> list.unique
  |> list.map(fn(result) {
    cast_frame.refused(
      client_cast_id: cast_id,
      spell4_id: spell4_id.value,
      result:,
    )
  })
}

/// The go of phase `phase` of a live cast, with the units its round struck: 0x7f4 to
/// the caster and the map, then the 0x7fb of the deflected ones (the client
/// accepts either order and drops a miss after the finish, `cast.miss_order`), the
/// spell's own cooldown at the go its method names, the current cast cleared as the
/// client does, the Proxies of the phase whose gates pass, and the finish after the
/// last go. A cast that is not live has no go.
fn go(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  cast_id cast_id: Int,
  phase phase: Int,
  in_area in_area: List(Int),
  struck struck: List(Struck),
  gates_passed gates_passed: Dict(Int, List(Int)),
  poses poses: Dict(Int, area.Pose),
  indexes indexes: Dict(Int, Int),
  units units: Dict(Int, prerequisite.FirstUnit),
  rolls rolls: List(Int),
  heal_rolls heal_rolls: List(hit.HealDraw),
  node_left_out node_left_out: Dict(Int, strike_tell.NodeLeftOut),
) -> #(State, List(Effect)) {
  case dict.get(cast.casts, cast_id) {
    Error(Nil) -> #(cast, [])
    Ok(live) -> {
      let spell = live.spell
      let go_count = spell_plan.go_count(spell:)
      let cast = case spell.cooldown_start {
        spell_plan.AtFirstGo if live.gone == 0 ->
          start_cooldown(cast:, spell:, now_ms:)
        spell_plan.AtLastGo if live.gone + 1 == go_count ->
          start_cooldown(cast:, spell:, now_ms:)
        spell_plan.AtFirstGo | spell_plan.AtLastGo | spell_plan.NotAtAGo -> cast
      }
      let cast = case live.stage_of {
        Some(ability)
          if spell.method == spell_plan.ChargeRelease && live.gone == 0
        -> start_cooldown(cast:, spell: ability, now_ms:)
        Some(_) | None -> cast
      }
      let current = case cast_gate.clears_current(cast:, live:, cast_id:) {
        True -> None
        False -> cast.current
      }
      let live = Live(..live, gone: live.gone + 1)
      let cast =
        State(..cast, current:, casts: dict.insert(cast.casts, cast_id, live))
      let struck = held_struck(cast:, caster:, spell:, struck:)
      let struck = case spell_plan.is_field(spell:) {
        False -> struck
        True ->
          list.filter(struck, fn(one) {
            !cast_field.outranked(
              cast:,
              cast_id:,
              spell:,
              started_ms: live.started_ms,
              unit_id: one.unit_id,
            )
          })
      }
      // The subject is read once here, before the children start and before the
      // finish: every gate of this go decides on the state before the go's own effects.
      let subject = cast_tick.subject_of(cast:, caster:)
      // A periodic Proxy is armed when what it asks at the go passes here (`Periodic.at_go`),
      // whether or not the player it ticks on is in the caster's sight: each tick reads its
      // condition and the sight again (`cast_tick.proxy_tick_child`, `child_started`).
      let #(passed, gate_logs, rolls) =
        cast_gate.go_gates(
          proxies: cast_gate.proxies_with_targets(
            spell:,
            phase:,
            primary_target: live.primary_target,
            struck:,
            spent: live.spent,
          ),
          subject:,
          rolls:,
        )
      let #(periodic, starting) =
        list.partition(passed, fn(proxy) { option.is_some(proxy.period) })
      let starting =
        list.filter_map(starting, fn(proxy) {
          aim_at_this_go(proxy:, caster:, live:, struck:)
          |> result.map(fn(aim) { #(proxy, aim) })
        })
      let #(gains, rolls) =
        cast_gate.gains_given(
          spell:,
          phase:,
          starting: list.map(starting, fn(one) { one.0 }),
          subject:,
          rolls:,
          spent: live.spent,
          fired: live.fired,
        )
      let #(applied, lasting_logs, rolls) =
        cast_control.lasting_applied(
          spell:,
          phase:,
          spent: live.spent,
          subject:,
          told: cast_gate.heal_told(
            _,
            primary_target: live.primary_target,
            struck:,
          ),
          rolls:,
        )
      let #(cast, restricting) =
        cast_control.restrictions_numbered(cast:, caster:, cast_id:, applied:)
      let aimed =
        aimed_with_nodes_left_out(
          applied:,
          caster:,
          live:,
          struck:,
          gates_passed:,
          phase:,
          restricting:,
          target_verdict: cast_tick.target_verdict_on(
            cast:,
            caster:,
            subject:,
            poses:,
            indexes:,
            units:,
          ),
          rolls:,
          heal_rolls:,
          node_left_out:,
          now_ms:,
        )
      let primary_pose = case live.primary_target == caster.unit_id {
        True -> None
        False -> option.from_result(dict.get(poses, live.primary_target))
      }
      // A periodic Proxy ticks from this go, on the caster, on the player the press named or,
      // aimed at the area, on the units inside the area at each tick; it gives its unit's node
      // its life but is listed in no 0x7f4 (`cast_tick.proxies_ticking`).
      let aimed =
        Aimed(
          ..aimed,
          ticking: list.flatten([
            aimed.ticking,
            cast_tick.proxies_ticking(
              proxies: periodic,
              caster:,
              primary_target: live.primary_target,
              press_target: press_target_of(live:, caster:),
              named_creature: live.named_creature,
              phase:,
              started_at: live.started_at,
              primary_pose:,
            ),
            cast_tick.gains_ticking(
              gains: cast_gate.ticking_gains(spell:, phase:, spent: live.spent),
              caster:,
            ),
          ]),
        )
      let go_message =
        cast_frame.go_message(
          cast_id:,
          phase:,
          place: place_of(placed: live.placed, caster:),
          area_effects: spell.area_effects,
          in_area:,
          struck: struck_listed(struck:, listed: aimed.units, node_left_out:),
          listed: aimed.units,
        )
        |> cast_frame.drains_listed_plain(drains: spell.drains)
        |> cast_frame.rental_lives_told(spell:)
      let missed = cast_frame.missed_message(cast_id:, struck:)
      let going =
        list.flatten([
          go_told(go: go_message),
          stack_refusals(cast_id:, spell4_id: spell.spell4_id, node_left_out:),
          case missed {
            Some(missed) -> [
              Send(frame: cast_frame.missed_frame(missed:)),
              Broadcast(news: unit_news.CastMissed(missed:)),
            ]
            None -> []
          },
        ])
      let immune =
        list.filter_map(struck, fn(one) {
          case one {
            Immune(unit_id:, ..) ->
              Ok(cast_frame.immunity_logged(
                caster_unit_id: caster.unit_id,
                unit_id:,
                spell4_id: spell.spell4_id,
              ))
            _ -> Error(Nil)
          }
        })
      let armor_logged =
        list.filter_map(struck, fn(one) {
          case one {
            Hit(unit_id:, armor_removed:, ..)
              | Immune(unit_id:, armor_removed:, ..)
              if armor_removed > 0
            ->
              Ok(cast_frame.armor_logged(
                caster_unit_id: caster.unit_id,
                unit_id:,
                spell4_id: spell.spell4_id,
                amount: armor_removed,
              ))
            Hit(..) | Immune(..) | Deflected(..) -> Error(Nil)
          }
        })
      let #(cast, drained) =
        drain.landing(
          cast:,
          dealt: drain.dealt_in(drains: spell.drains, struck:),
          caster:,
          cast_id:,
          spell: cast_proc.event_spell(spell:),
          fired: live.fired,
        )
      let shown =
        cast_control.restrictions_shown(restricting:, cast_id:, caster:)
      let #(cast, removed) = removed_by_go(cast:, aimed:, now_ms:)
      let #(cast, logged) =
        cast_frame.states_logged(
          cast:,
          caster:,
          spell4_id: spell.spell4_id,
          aimed:,
          now_ms:,
        )
      let #(cast, given) =
        cast_proc.nodes_given(
          cast:,
          cast_id:,
          aimed:,
          struck:,
          left_out: dict.keys(node_left_out),
          now_ms:,
        )
      let #(cast, ticks) =
        cast_tick.ticks_armed(
          cast:,
          cast_id:,
          go: live.gone,
          from_ms: now_ms,
          rows: aimed.ticking,
        )
      let #(cast, never_held) =
        cast_proc.procs_held(cast:, cast_id:, caster:, aimed:)
      let #(cast, modifying) =
        cast_control.modifiers_armed(
          cast:,
          cast_id:,
          caster:,
          passed_in: cast_state.passed_in_of(live:),
          aimed:,
          struck:,
          spell:,
          press_target: press_target_of(live:, caster:),
          started_ms: live.started_ms,
          now_ms:,
        )
      let #(cast, throwing) =
        cast_control.struck_moves_armed(
          cast:,
          cast_id:,
          reached: aimed.reached,
          struck:,
        )
      let despawning =
        cast_control.despawns_told(
          cast:,
          reached: aimed.reached,
          struck:,
          went_at_ms: now_ms,
        )
      let unit_states =
        cast_control.unit_states_told(
          cast:,
          reached: aimed.reached,
          struck:,
          went_at_ms: now_ms,
        )
      let #(cast, healing) = cast_heal.heals_armed(cast:, cast_id:, aimed:)
      let #(cast, restriction_timers) =
        cast_control.restrictions_armed(cast:, cast_id:, restricting:)
      let #(cast, cooldowns) =
        cooldowns_armed(
          cast:,
          cast_id:,
          aimed:,
          longer_of_delay_and_duration: spell.longer_of_delay_and_duration,
          now_ms:,
        )
      let #(cast, summoned, summoning, rolls_left) =
        summons_applied(
          cast:,
          caster:,
          cast_id:,
          live:,
          phase:,
          subject:,
          rolls: aimed.rolls_left,
          now_ms:,
        )
      let #(cast, dismounting) =
        dismounts_applied(cast:, caster:, live:, applied:, now_ms:)
      let #(cast, mounting) =
        mounts_applied(cast:, caster:, cast_id:, applied:, now_ms:)
      let #(cast, calling) =
        pets_applied(cast:, caster:, cast_id:, live:, phase:, applied:, now_ms:)
      let before_children = cast
      let #(cast, children, _) =
        list.fold(starting, #(cast, [], rolls_left), fn(so_far, one) {
          let #(cast, effects, rolls) = so_far
          let #(proxy, aim) = one
          let #(cast, more, rolls, started) =
            children(
              cast:,
              caster:,
              now_ms:,
              proxy: spell_plan.Proxy(
                ..proxy,
                spell: spell_plan.closed_over(
                  spell: proxy.spell,
                  holder: live.spell,
                ),
              ),
              targets: aim.units,
              players: aim.players,
              creatures: aim.creatures,
              root: live.root,
              parent: live.spell.spell4_id,
              counted_with: live.counted_with,
              from: cast_state.handed_down(live:),
              fired: live.fired,
              placed: live.placed,
              subject:,
              poses:,
              indexes:,
              units:,
              rolls:,
            )
          let cast = remembered(cast:, cast_id:, proxy:, started:)
          #(cast, list.append(effects, more), rolls)
        })
      // The limiter of a bot is the child this go started.
      let #(cast, limiting) = case summoning {
        False -> #(cast, [])
        True ->
          set.difference(cast_ids(cast:), cast_ids(cast: before_children))
          |> set.to_list
          |> list.sort(int.compare)
          |> list.map(summon.LimiterStarted(cast_id:, limiter: _))
          |> summons_stepped(cast:, inputs: _, now_ms:)
      }
      let #(cast, fielded) = case
        spell_plan.is_field(spell:) && live.gone == 1
      {
        True ->
          cast_field.opened(
            cast:,
            cast_id:,
            field: Field(
              live:,
              phase:,
              primary_pose:,
              ends_ms: spell_plan.aura_ends_ms(
                spell:,
                started_ms: live.started_ms,
              ),
              holds_caster: cast_gate.caster_counted(struck),
            ),
            now_ms:,
          )
        False -> #(cast, [])
      }
      let #(cast, stealth) =
        stealth_changed_by_go(
          cast:,
          caster:,
          cast_id:,
          spell:,
          applied:,
          last_go: live.gone >= go_count,
          now_ms:,
        )
      let #(cast, finished) = case
        live.gone == go_count
        && {
          live.finish_due || option.is_none(spell_plan.finish_after_ms(spell:))
        }
      {
        True ->
          case dict.get(cast.casts, cast_id) {
            Ok(live) -> finish_or_linger(cast:, cast_id:, live:, now_ms:)
            Error(Nil) -> #(cast, [])
          }
        False -> #(cast, [])
      }
      // A cast that goes on after this go has its `NodesEnd` timer started for the
      // earliest end of its nodes; one that ended or lingers did that in its end.
      let #(cast, armed) = case
        cast_tick.nodes_aimed(aimed:) != [] && dict.has_key(cast.casts, cast_id)
      {
        True -> cast_tick.rearmed(cast:, cast_id:, now_ms:)
        False -> #(cast, [])
      }
      // The activation is applied by the cast's last go: a channel's Activate row is
      // delayed to it (Spell4Effects 10256, delayTime 2999 of a 3000 ms channel), though
      // every go lists the row (phaseFlags 1 names every pulse of a channel without
      // spellChannelFlags bit 1). A cast stopped before its last go
      // activates nothing: the server's choice, since the client's own handling of the
      // Activate effect (`Spell4Effects.effectType.7`) is not read here for a stopped
      // channel. An item's cast of a spell with no Activate row is no use of its target:
      // the Activate effect is what makes a use (`Spell4Effects.effectType.7`).
      let activated = case live.activation {
        Some(
          Activating(unit_id:, creature_id:, alive_at_press:, by_item:, ..) as activating,
        ) ->
          case live.gone == go_count && makes_a_use(activating:) {
            True -> [
              Activated(
                unit_id:,
                creature_id:,
                alive_at_press:,
                by_item:,
                cast_id: Some(cast_id),
              ),
              ..used_unit_ends(activating:, now_ms:)
            ]
            False -> []
          }
        None -> []
      }
      // A bind cast's last go binds the terminal's bind point, as the activation is applied:
      // a cast stopped before it binds nothing.
      let bound = case live.activation {
        Some(Activating(bind_point_id: Some(bind_point_id), ..)) ->
          case live.gone == go_count {
            True -> [Bound(bind_point_id:)]
            False -> []
          }
        Some(_) | None -> []
      }
      // The first go of a quest button's cast counts the objective: a later go of the
      // same cast counts nothing more.
      let counted = case live.pressed == Some(QuestButton) && live.gone == 1 {
        True -> [
          ShortcutCast(spell4_id: spell.spell4_id.value, target: live.aimed),
        ]
        False -> []
      }
      // A recall's, an escape's, a craft's, a grid finish's or a rapid transport's last go raises
      // its completion, as the activation is applied: a cast stopped before it moves nobody and
      // makes nothing.
      let recalled = case live.pressed, live.gone == go_count {
        Some(Recall(..) as from), True
        | Some(Escape as from), True
        | Some(Craft(..) as from), True
        | Some(GridFinish(..) as from), True
        | Some(RapidTransport(..) as from), True
        | Some(GoTo(..) as from), True
        -> [Completed(from:)]
        Some(Recall(..)), False
        | Some(Escape), False
        | Some(Craft(..)), False
        | Some(GridFinish(..)), False
        | Some(RapidTransport(..)), False
        | Some(GoTo(..)), False
        | Some(QuestButton), _
        | Some(Item(..)), _
        | None, _
        -> []
      }
      let #(cast, quest_advances) =
        quest_advances_armed(cast:, cast_id:, caster:, aimed:, live:)
      let #(cast, charge_gives) =
        charges_given(cast:, cast_id:, caster:, aimed:, live:)
      // Only a quest button's tool is kept: an ability that missed its target, or that the
      // target was immune to, holds nothing on it and may be cast at it again.
      let cast = case live.pressed == Some(QuestButton) {
        True ->
          cast_tick.kept_after_go(
            cast:,
            caster:,
            spell:,
            cast_id:,
            unit_id: live.primary_target,
          )
        False -> cast
      }
      #(
        cast,
        list.flatten([
          going,
          drained,
          immune,
          armor_logged,
          shown,
          logged,
          removed,
          given,
          ticks,
          never_held,
          modifying,
          throwing,
          despawning,
          unit_states,
          healing,
          restriction_timers,
          cooldowns,
          gains,
          gate_logs,
          lasting_logs,
          aimed.reach_logs,
          summoned,
          dismounting,
          mounting,
          calling,
          children,
          limiting,
          fielded,
          stealth,
          finished,
          activated,
          bound,
          recalled,
          counted,
          quest_advances,
          charge_gives,
          armed,
        ]),
      )
    }
  }
}

/// The bot rows of this go whose caster gates pass, each given to the summon rule: what it
/// decided, and whether a row passed, which makes the child this go starts its limiter.
fn summons_applied(
  cast cast: State,
  caster caster: Caster,
  cast_id cast_id: Int,
  live live: Live,
  phase phase: Int,
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
  now_ms now_ms: Int,
) -> #(State, List(Effect), Bool, List(Int)) {
  let spell = live.spell
  let rows =
    spell_effect.in_phase(spell.effects, phase:, spent: live.spent)
    |> list.filter_map(fn(effect) { spell_plan.as_summon(kind: effect.kind) })
  let #(passing, logs, rolls) =
    cast_gate.gated(
      rows:,
      gates: fn(row: spell_plan.BotSummon) {
        cast_gate.caster_gates(condition: row.condition)
      },
      what: fn(row) {
        "the bot of Spell4Effects " <> int.to_string(row.effect_id.value)
      },
      outcome: "no bot is made",
      subject:,
      rolls:,
    )
  let inputs =
    list.map(passing, fn(row) {
      summon.Summoned(
        owner: caster.unit_id,
        key: summon.Key(cast_id:, effect_id: row.effect_id, phase:),
        spell4_id: spell.spell4_id,
        spell4_base: spell.spell4_base_id,
        kind: spell_plan.EngineerBot,
        bot: summon.Bot(creature_id: row.creature_id, attack: row.attack),
        alive: !caster.dead,
      )
    })
  let #(cast, made) = summons_stepped(cast:, inputs:, now_ms:)
  #(cast, list.append(logs, made), passing != [], rolls)
}

/// The ids of the casts the state holds, live or lingering.
fn cast_ids(cast cast: State) -> Set(Int) {
  set.from_list(list.append(dict.keys(cast.casts), dict.keys(cast.lingering)))
}

/// Each input to the summon rule in turn, carried out (`summon_stepped`).
fn summons_stepped(
  cast cast: State,
  inputs inputs: List(summon.Input),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  list.fold(inputs, #(cast, []), fn(so_far, input) {
    let #(cast, done) = so_far
    let #(cast, more) = summon_stepped(cast:, input:, now_ms:)
    #(cast, list.append(done, more))
  })
}

/// One input to the summon rule, carried out: a summon made or gone is told to the unit,
/// and a limiter it ends is a cast that ends early.
fn summon_stepped(
  cast cast: State,
  input input: summon.Input,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(summons, effects) = summon.step(cast.summons, input)
  list.fold(effects, #(State(..cast, summons:), []), fn(so_far, effect) {
    let #(cast, done) = so_far
    let #(cast, more) = case effect {
      summon.Made(summon:) -> #(cast, [SummonMade(summon:)])
      summon.Gone(summon:) -> #(cast, [SummonGone(summon:)])
      summon.EndCast(cast_id:) ->
        cast_ended_by_id(cast:, cast_id:, now_ms:)
        |> result.unwrap(#(cast, []))
    }
    #(cast, list.append(done, more))
  })
}

/// Each summon whose limiter's cast is over ends: the owner took the buff off, or a row
/// removed it.
fn limiters_reconciled(
  cast cast: State,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  summon.out(cast.summons)
  |> list.filter_map(fn(one) { option.to_result(one.limiter, Nil) })
  |> list.filter(fn(limiter) {
    !dict.has_key(cast.casts, limiter) && !dict.has_key(cast.lingering, limiter)
  })
  |> list.map(summon.LimiterEnded)
  |> summons_stepped(cast:, inputs: _, now_ms:)
}

/// What a go does to the caster's stealth, after the go's other effects: each Stealth row
/// that applied adds its source (the cast `cast_id`, the row's effect) with the row's
/// `Breaks`; a RemoveStealth row that applied ends every source; then a spell whose
/// `stealth_change` ends stealth at this go (`EndsStealthAtEachGo`, or
/// `EndsStealthAfterLastGo` when `last_go`) ends the sources of the other casts. A cast
/// never ends the sources of its own Stealth rows, whichever go applied them. A source
/// ends as `cast.stealth` loses it and its cast's node leaves the caster, as `cast_proc.node_off`
/// takes a type 80 removal's (0x811, and the 0x7fe of a lingering cast of a method the
/// client keeps). A go with no row, and no source to end, changes nothing.
///
/// A cast of `EndsStealthAfterLastGo` that stops before its last go does not reach this
/// for the goes it missed; `end_live_cast` ends the stealth when it stops after a go.
fn stealth_changed_by_go(
  cast cast: State,
  caster caster: Caster,
  cast_id cast_id: Int,
  spell spell: Spell,
  applied applied: Applied,
  last_go last_go: Bool,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let stealth = cast_state.passed_of(applied:, as_kind: spell_plan.as_stealth)
  let remove_stealth =
    cast_state.passed_of(applied:, as_kind: spell_plan.as_remove_stealth)
  case cast_state.stealthed(cast:), stealth, remove_stealth {
    False, [], [] -> #(cast, [])
    _, _, _ -> {
      let cast =
        State(
          ..cast,
          stealth: list.fold(stealth, cast.stealth, fn(held, row) {
            dict.insert(
              held,
              unit_properties.Source(cast_id:, effect_id: row.effect_id),
              row.breaks,
            )
          }),
        )
      let #(cast, removed) = case remove_stealth {
        [] -> #(cast, [])
        [_, ..] ->
          cast_proc.stealth_ended(
            cast:,
            caster:,
            sources: dict.keys(cast.stealth),
            now_ms:,
          )
      }
      let #(cast, broken) = case spell.stealth_change, last_go {
        spell_plan.EndsStealthAtEachGo, _
        | spell_plan.EndsStealthAfterLastGo, True
        ->
          cast_proc.stealth_ended(
            cast:,
            caster:,
            sources: cast_press.other_casts_sources(cast:, cast_id:),
            now_ms:,
          )
        spell_plan.EndsStealthAfterLastGo, False | spell_plan.KeepsStealth, _ -> #(
          cast,
          [],
        )
      }
      #(cast, list.append(removed, broken))
    }
  }
}

/// Whether a go of phase `phase` lists the activation's Activate effect. A channel lists
/// it at the gos its phaseFlags name: Spell4Effects 10256 names every pulse (phaseFlags 1 in a
/// channel without spellChannelFlags bit 1, `spell_plan.effects_by_spell`), and a masked row
/// would name only its pulses (`cast.channel_sequence`). A spell cast as a Normal one goes
/// once, so it lists every row, whatever phase the row names (an activate cast drops the
/// phases, `cast_press.activation_spell`).
fn activation_listed_at(
  live live: Live,
  phase phase: Int,
) -> fn(activate.ActivateEffect) -> Bool {
  fn(effect: activate.ActivateEffect) {
    live.spell.method != spell_plan.Channeled
    || spell_effect.names_phase(phase_flags: effect.phase_flags, phase:)
  }
}

/// The walk of `reached_by`: the effects reached so far in rank order, the debug lines of
/// the target gates in the order the effects were walked, and the rolls left.
type Walk {
  Walk(reached: List(Reached), logs: List(Effect), rolls: List(Int))
}

/// The units each applied effect reaches, walking the effects in rank order, which is the order
/// their target gates draw rolls in. A row aimed at units is taken to each unit its aim names
/// that stands past the struck gates and the row's target apply prerequisite (`reach_units`);
/// a row that stands on the caster alone is kept on the caster.
fn reached_by(
  applied applied: Applied,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
  gates_passed gates_passed: Dict(Int, List(Int)),
  target_verdict target_verdict: TargetVerdict,
  rolls rolls: List(Int),
  now_ms now_ms: Int,
) -> Walk {
  list.fold(
    applied.passed,
    Walk(reached: [], logs: [], rolls:),
    fn(walk, planned) {
      case planned.kind {
        spell_plan.ProxyEffect(..)
        | spell_plan.ReturnProxyEffect(..)
        | spell_plan.GainEffect(..)
        | spell_plan.RemoveStealthEffect(..)
        | spell_plan.DelayEffect(..)
        | spell_plan.ControlEffect(..) -> walk
        spell_plan.QuestAdvanceEffect(quest_advance: row) ->
          reach_units(
            walk:,
            planned:,
            row:,
            aim: row.aim,
            stands: fn(_) { True },
            condition: row.condition,
            what: "the QuestAdvanceObjective effect "
              <> int.to_string(row.effect_id.value),
            caster:,
            live:,
            struck:,
            gates_passed:,
            target_verdict:,
          )
        spell_plan.LastingEffect(lasting: row) ->
          reach_units(
            walk:,
            planned:,
            row:,
            aim: row.aim,
            stands: fn(_) { True },
            condition: row.condition,
            what: "the lasting effect " <> int.to_string(row.effect_id.value),
            caster:,
            live:,
            struck:,
            gates_passed:,
            target_verdict:,
          )
        spell_plan.RemoveEffect(remove: row) ->
          reach_units(
            walk:,
            planned:,
            row:,
            aim: row.aim,
            stands: fn(_) { True },
            condition: row.condition,
            what: "the SpellForceRemove effect "
              <> int.to_string(row.effect_id.value),
            caster:,
            live:,
            struck:,
            gates_passed:,
            target_verdict:,
          )
        spell_plan.ModifierEffect(modifier: row) -> {
          let press_target = press_target_of(live:, caster:)
          let aura_ends_ms =
            spell_plan.aura_ends_ms(
              spell: live.spell,
              started_ms: live.started_ms,
            )
          let what =
            "the "
            <> cast_control.modifier_kind_named(row:)
            <> " effect "
            <> int.to_string(row.effect_id.value)
          let walk =
            reach_units(
              walk:,
              planned:,
              row:,
              aim: spell_plan.modifier_aim(modifier: row),
              stands: fn(entry) {
                cast_gate.modifier_applies(
                  row: entry.0,
                  unit_id: entry.1,
                  caster:,
                  struck:,
                  press_target:,
                  aura_ends_ms:,
                  ends_with_holder: spell_plan.ends_with_holder(
                    spell: live.spell,
                  ),
                  go_ms: now_ms,
                )
              },
              condition: row.condition,
              what:,
              caster:,
              live:,
              struck:,
              gates_passed:,
              target_verdict:,
            )
          Walk(
            ..walk,
            logs: list.append(
              walk.logs,
              unit_refusals(
                row:,
                aim: spell_plan.modifier_aim,
                refusal: fn(entry) {
                  cast_gate.modifier_refusal(
                    row: entry.0,
                    unit_id: entry.1,
                    caster:,
                    struck:,
                    press_target:,
                    aura_ends_ms:,
                    ends_with_holder: spell_plan.ends_with_holder(
                      spell: live.spell,
                    ),
                    go_ms: now_ms,
                  )
                },
                what:,
                verb: "applied",
                caster:,
                live:,
                struck:,
              ),
            ),
          )
        }
        spell_plan.StruckMoveEffect(struck_move: row) ->
          reach_units(
            walk:,
            planned:,
            row:,
            aim: row.aim,
            stands: fn(entry) {
              result.is_ok(cast_gate.creature_hit(struck:, unit_id: entry.1))
            },
            condition: row.condition,
            what: "the ForcedMove effect " <> int.to_string(row.effect_id.value),
            caster:,
            live:,
            struck:,
            gates_passed:,
            target_verdict:,
          )
        spell_plan.DespawnEffect(despawn: row) ->
          reach_units(
            walk:,
            planned:,
            row:,
            aim: row.aim,
            stands: fn(entry) {
              result.is_ok(cast_gate.creature_hit(struck:, unit_id: entry.1))
            },
            condition: row.condition,
            what: "the DespawnUnit effect "
              <> int.to_string(row.effect_id.value),
            caster:,
            live:,
            struck:,
            gates_passed:,
            target_verdict:,
          )
        spell_plan.UnitStateEffect(unit_state: row) ->
          reach_units(
            walk:,
            planned:,
            row:,
            aim: row.aim,
            stands: fn(entry) {
              result.is_ok(cast_gate.creature_hit(struck:, unit_id: entry.1))
            },
            condition: row.condition,
            what: "the UnitStateSet effect "
              <> int.to_string(row.effect_id.value),
            caster:,
            live:,
            struck:,
            gates_passed:,
            target_verdict:,
          )
        // The area's part of an instant heal reaches the caster by the strike's answer
        // alone, so the caster's place in the round is left out of the units the aim names. A
        // periodic one is gated here for the caster as for every unit, and ticks on it.
        spell_plan.HealEffect(heal: row) ->
          reach_units(
            walk: caster_taken(walk:, planned:, row:, caster:, struck:),
            planned:,
            row:,
            aim: row.aim,
            stands: fn(_) { True },
            condition: row.condition,
            what: "the Heal or HealShields effect "
              <> int.to_string(row.effect_id.value),
            caster:,
            live:,
            struck: case row {
              spell_plan.Heal(..) -> cast_gate.without_the_caster(struck:)
              spell_plan.TickingHeal(..) -> struck
            },
            gates_passed:,
            target_verdict:,
          )
        spell_plan.ProcEffect(proc: row) ->
          proc_reached(
            walk:,
            planned:,
            row:,
            caster:,
            live:,
            struck:,
            gates_passed:,
            target_verdict:,
            now_ms:,
          )
        spell_plan.ForcedMoveEffect(..)
        | spell_plan.CooldownEffect(..)
        | spell_plan.ChargeGiveEffect(..)
        | spell_plan.SummonEffect(..)
        | spell_plan.MountEffect(..)
        | spell_plan.PetEffect(..)
        | spell_plan.DismountEffect(..)
        | spell_plan.StealthEffect(..) ->
          Walk(
            ..walk,
            reached: list.append(walk.reached, [
              Reached(effect: planned, unit_id: caster.unit_id, product: Plain),
            ]),
          )
      }
    },
  )
}

/// The walk after a Proc row: a row of the caster's own stands on the caster, and a row held by
/// the player the press named or by the allies the round hit stands on each player that holds it
/// (`cast_gate.proc_applies`), with a debug line for each player the row names and is not held by.
fn proc_reached(
  walk walk: Walk,
  planned planned: spell_effect.PlannedEffect(spell_plan.Kind),
  row row: spell_plan.ProcRow,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
  gates_passed gates_passed: Dict(Int, List(Int)),
  target_verdict target_verdict: TargetVerdict,
  now_ms now_ms: Int,
) -> Walk {
  case row.holder {
    spell_plan.HeldByCaster ->
      Walk(
        ..walk,
        reached: list.append(walk.reached, [
          Reached(effect: planned, unit_id: caster.unit_id, product: Plain),
        ]),
      )
    spell_plan.HeldByPrimaryTarget | spell_plan.HeldByAreaAllies -> {
      let press_target = press_target_of(live:, caster:)
      let aura_ends_ms =
        spell_plan.aura_ends_ms(spell: live.spell, started_ms: live.started_ms)
      let what = "the Proc effect " <> int.to_string(row.effect_id.value)
      let walk =
        reach_units(
          walk:,
          planned:,
          row:,
          aim: spell_plan.proc_aim(proc: row),
          stands: fn(entry) {
            cast_gate.proc_applies(
              row: entry.0,
              unit_id: entry.1,
              caster:,
              struck:,
              press_target:,
              aura_ends_ms:,
              go_ms: now_ms,
            )
          },
          condition: row.condition,
          what:,
          caster:,
          live:,
          struck:,
          gates_passed:,
          target_verdict:,
        )
      let refusals =
        unit_refusals(
          row:,
          aim: spell_plan.proc_aim,
          refusal: fn(entry) {
            cast_gate.proc_refusal(
              row: entry.0,
              unit_id: entry.1,
              caster:,
              struck:,
              press_target:,
              aura_ends_ms:,
              go_ms: now_ms,
            )
          },
          what:,
          verb: "held",
          caster:,
          live:,
          struck:,
        )
      Walk(..walk, logs: list.append(walk.logs, refusals))
    }
  }
}

/// The walk with the heal row `row` on the caster first when the round holds the caster as a
/// candidate the strike let the row through for (`cast_gate.caster_took`): a row aimed at the
/// area alone, which names no caster of its own. The strike gated it, so the go does not.
fn caster_taken(
  walk walk: Walk,
  planned planned: spell_effect.PlannedEffect(spell_plan.Kind),
  row row: spell_plan.Heal,
  caster caster: Caster,
  struck struck: List(Struck),
) -> Walk {
  use <- bool.guard(
    when: !cast_gate.caster_took(struck:, effect_id: row.effect_id),
    return: walk,
  )
  Walk(
    ..walk,
    reached: list.append(walk.reached, [
      Reached(effect: planned, unit_id: caster.unit_id, product: Plain),
    ]),
  )
}

/// The player the cast is truly aimed at, for its rows aimed at the primary target: the one
/// named (`Live.named_player`: by a bag press, or for a child by what started it, the caster
/// included), or the caster for a cast that is no child and is on the caster. A cast at a
/// creature, which a quest button or an activation makes, names no player, and a child that
/// names none has the caster only as a stand-in, so both give none.
fn press_target_of(live live: Live, caster caster: Caster) -> Option(Int) {
  case live.named_player, live.parent {
    Some(player), _ -> Some(player)
    None, None if live.primary_target == caster.unit_id -> Some(caster.unit_id)
    None, _ -> None
  }
}

/// A debug line for each unit the row's aim names that `refusal` says the row does not
/// land on (the player the press named, or a player the round hit): "`what` on unit N is not
/// `verb`: why". `verb` is "applied" for a change the row gives and "held" for a proc it holds.
fn unit_refusals(
  row row: row,
  aim aim: fn(row) -> spell_plan.Aim,
  refusal refusal: fn(#(row, Int)) -> Option(String),
  what what: String,
  verb verb: String,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
) -> List(Effect) {
  cast_gate.rows_with_units(
    rows: [row],
    aim:,
    caster:,
    primary_target: live.primary_target,
    struck:,
  )
  |> list.filter_map(fn(entry) {
    refusal(entry)
    |> option.to_result(Nil)
    |> result.map(fn(why) {
      Log(
        level: LogDebug,
        text: what
          <> " on unit "
          <> int.to_string(entry.1)
          <> " is not "
          <> verb
          <> ": "
          <> why,
      )
    })
  })
}

/// The walk after one row: an entry for the row on each unit its aim names that `stands`,
/// passes the struck gates and passes the row's target apply prerequisite, a debug line for
/// each the server cannot tell, and the rolls left (`cast_gate.reaching`).
///
/// No row reaches a player the cast may put none on (`player_state.takes_no_row`): the
/// caster's duel opponent, so that nothing of a duel outlasts it, and any player who is no
/// ally, whom an attack may not strike. A debug line says so for each row that names one. A row
/// that takes the caster's own changes off (`RemoveEffect`) still does, since those are from
/// before.
fn reach_units(
  walk walk: Walk,
  planned planned: spell_effect.PlannedEffect(spell_plan.Kind),
  row row: row,
  aim aim: spell_plan.Aim,
  stands stands: fn(#(row, Int)) -> Bool,
  condition condition: spell_plan.Condition,
  what what: String,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
  gates_passed gates_passed: Dict(Int, List(Int)),
  target_verdict target_verdict: TargetVerdict,
) -> Walk {
  let leaves_nothing = result.is_ok(spell_plan.as_remove(planned.kind))
  let #(withheld, named) =
    cast_gate.rows_with_units(
      rows: [row],
      aim: fn(_) { aim },
      caster:,
      primary_target: live.primary_target,
      struck:,
    )
    |> list.partition(fn(entry) {
      !leaves_nothing
      && player_state.takes_no_row(
        unit_id: entry.1,
        player: dict.get(caster.other_players, entry.1),
        group_id: caster.group_id,
        duel_opponent: caster.duel_opponent,
      )
    })
  let left_out =
    list.map(withheld, fn(entry) {
      Log(
        level: LogDebug,
        text: what
          <> " on unit "
          <> int.to_string(entry.1)
          <> " is not applied: the player is the caster's duel opponent, on which nothing lasts, or no ally, on which an attack puts nothing",
      )
    })
  let standing = list.filter(named, stands)
  let answered = fn(entry: #(row, Int)) {
    cast_gate.heal_answered(kind: planned.kind, struck:, unit_id: entry.1)
  }
  let #(checked, logs, rolls) =
    standing
    |> list.filter(fn(entry) { !answered(entry) })
    |> cast_gate.passing_struck_gates(
      effect_id: fn(_) { planned.effect_id },
      spell: live.spell,
      caster_unit_id: caster.unit_id,
      gates_passed:,
    )
    |> cast_gate.reaching(
      condition: fn(_) { condition },
      what: fn(_) { what },
      target_verdict:,
      rolls: walk.rolls,
    )
  let entries =
    list.filter(standing, fn(entry) {
      answered(entry) || list.any(checked, fn(reached) { reached.1 == entry.1 })
    })
  Walk(
    reached: list.append(
      walk.reached,
      list.map(entries, fn(entry) {
        Reached(effect: planned, unit_id: entry.1, product: Plain)
      }),
    ),
    logs: list.flatten([walk.logs, left_out, logs]),
    rolls:,
  )
}

/// What the reach stage made of each effect it reached beside its unit, and the debug lines
/// of the heals it left: a heal on the caster is worked out and a heal on a player that
/// answered it is described from its answer (`cast_heal.healed_on`), and a cooldown row is told whether it is kept for the cooldowns that start later
/// (`cast_control.cooldown_kept`); any other effect stands as it is.
fn products_made(
  reached reached: List(Reached),
  caster caster: Caster,
  passed_in passed_in: Option(Float),
  struck struck: List(Struck),
  heal_rolls heal_rolls: List(hit.HealDraw),
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
) -> #(List(Reached), List(Effect)) {
  let #(_, made) =
    list.map_fold(reached, heal_rolls, fn(rolls, entry) {
      case entry.effect.kind {
        spell_plan.HealEffect(heal: row) -> {
          let #(heal_roll, rolls) = case row, entry.unit_id == caster.unit_id {
            spell_plan.Heal(..), True -> hit.heal_roll_taken(rolls:)
            spell_plan.Heal(..), False
            | spell_plan.TickingHeal(..), True
            | spell_plan.TickingHeal(..), False
            -> #(hit.no_heal_draw, rolls)
          }
          let #(product, logs) =
            cast_heal.healed_on(
              row:,
              unit_id: entry.unit_id,
              caster:,
              passed_in:,
              struck:,
              heal_roll:,
            )
          #(rolls, #(Reached(..entry, product:), logs))
        }
        spell_plan.CooldownEffect(modifier: row) -> #(
          rolls,
          #(
            Reached(
              ..entry,
              product: CooldownKept(kept: cast_control.cooldown_kept(
                row:,
                longer_of_delay_and_duration:,
              )),
            ),
            [],
          ),
        )
        spell_plan.ProxyEffect(..)
        | spell_plan.ReturnProxyEffect(..)
        | spell_plan.GainEffect(..)
        | spell_plan.LastingEffect(..)
        | spell_plan.RemoveEffect(..)
        | spell_plan.ModifierEffect(..)
        | spell_plan.ForcedMoveEffect(..)
        | spell_plan.StruckMoveEffect(..)
        | spell_plan.StealthEffect(..)
        | spell_plan.RemoveStealthEffect(..)
        | spell_plan.ProcEffect(..)
        | spell_plan.ControlEffect(..)
        | spell_plan.DespawnEffect(..)
        | spell_plan.UnitStateEffect(..)
        | spell_plan.DelayEffect(..)
        | spell_plan.QuestAdvanceEffect(..)
        | spell_plan.ChargeGiveEffect(..)
        | spell_plan.SummonEffect(..)
        | spell_plan.MountEffect(..)
        | spell_plan.PetEffect(..)
        | spell_plan.DismountEffect(..) -> #(rolls, #(entry, []))
      }
    })
  #(
    list.map(made, fn(entry) { entry.0 }),
    list.flat_map(made, fn(entry) { entry.1 }),
  )
}

/// What a go reaches: the effects it reaches (`reached_by`) with what the reach stage made
/// of each (`products_made`), the units the go lists them on and the crowd-control states
/// and restrictions it holds, with the rolls the target gates left.
pub fn aimed_at(
  applied applied: Applied,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
  gates_passed gates_passed: Dict(Int, List(Int)),
  phase phase: Int,
  restricting restricting: List(Restricting),
  target_verdict target_verdict: TargetVerdict,
  rolls rolls: List(Int),
  heal_rolls heal_rolls: List(hit.HealDraw),
  now_ms now_ms: Int,
) -> Aimed {
  aimed_with_nodes_left_out(
    applied:,
    caster:,
    live:,
    struck:,
    gates_passed:,
    phase:,
    restricting:,
    target_verdict:,
    rolls:,
    heal_rolls:,
    node_left_out: dict.new(),
    now_ms:,
  )
}

/// `aimed_at` for a go whose round left some creatures' nodes out (`node_left_out`): those
/// units get none of the rows that would give them a node.
fn aimed_with_nodes_left_out(
  applied applied: Applied,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
  gates_passed gates_passed: Dict(Int, List(Int)),
  phase phase: Int,
  restricting restricting: List(Restricting),
  target_verdict target_verdict: TargetVerdict,
  rolls rolls: List(Int),
  heal_rolls heal_rolls: List(hit.HealDraw),
  node_left_out node_left_out: Dict(Int, strike_tell.NodeLeftOut),
  now_ms now_ms: Int,
) -> Aimed {
  let walk =
    reached_by(
      applied:,
      caster:,
      live:,
      struck:,
      gates_passed:,
      target_verdict:,
      rolls:,
      now_ms:,
    )
  let #(reached, heal_logs) =
    products_made(
      reached: walk.reached,
      caster:,
      passed_in: cast_state.passed_in_of(live:),
      struck:,
      heal_rolls:,
      longer_of_delay_and_duration: live.spell.longer_of_delay_and_duration,
    )
  // A creature whose ledger left the node out gets none of the rows that would give it one:
  // they are not listed, armed or timed (`went`).
  let reached =
    list.filter(reached, fn(entry) {
      !{
        dict.has_key(node_left_out, entry.unit_id)
        && cast_tick.gives_a_node(entry:)
      }
    })
  let rolls = walk.rolls
  let controls = cast_control.controls_landed(struck:)
  let restrictions = list.map(restricting, fn(one) { #(one, caster.unit_id) })
  let ticking =
    list.append(
      cast_heal.ticking_struck(struck: cast_gate.struck_gates_applied(
        struck:,
        spell: live.spell,
        gates_passed:,
      )),
      cast_heal.ticking_heals(
        reached:,
        caster:,
        passed_in: cast_state.passed_in_of(live:),
      ),
    )
  let listed =
    list.flatten([
      reached_listed(reached:),
      list.map(ticking, fn(row) {
        #(
          row.unit_id,
          cast_state.listed_without_row(
            effect_id: row.effect_id,
            delay_ms: row.schedule.delay_ms,
            damage: None,
          ),
        )
      }),
      list.map(controls, fn(entry) {
        #(entry.1, cast_state.listed_by_control(tell: entry.0.tell))
      }),
      list.map(restrictions, fn(entry) {
        #(
          entry.1,
          Listed(
            effect_id: entry.0.row.effect_id,
            delay_ms: entry.0.row.row.delay_ms,
            until_removed: lasts.is_until_removed(entry.0.row.row.lasts),
            instance_id: Some(entry.0.instance_id),
            damage: None,
          ),
        )
      }),
      case live.activation {
        Some(Activating(unit_id:, effects:, ..)) ->
          effects
          |> list.filter(activation_listed_at(live:, phase:))
          |> list.map(fn(effect) {
            #(
              unit_id,
              cast_state.listed_without_row(
                effect_id: effect.effect_id,
                delay_ms: effect.delay_ms,
                damage: None,
              ),
            )
          })
        None -> []
      },
    ])
  let units =
    list.fold(listed, [], fn(units: List(#(Int, List(Listed))), entry) {
      case list.key_find(units, entry.0) {
        Ok(on_unit) ->
          list.key_set(units, entry.0, list.append(on_unit, [entry.1]))
        Error(Nil) -> list.append(units, [#(entry.0, [entry.1])])
      }
    })
  Aimed(
    units:,
    reached:,
    reach_logs: list.append(walk.logs, heal_logs),
    controls:,
    restrictions:,
    ticking:,
    rolls_left: rolls,
  )
}

/// What the effects a go reached are listed as on their units, in the order the client's
/// list shows them: a Stealth row, a Proc row, a Fluff row, a property modifier, a forced
/// move on the caster, a struck move, a cooldown row, a SpellForceRemove row and a heal that
/// lands on the caster or that a player applied to itself, each kind's rows in the order they
/// were reached. This is not the plan's rank order, so the kind's place is named here. An
/// effect the go does not list (a Proxy, a gain, a RemoveStealth, a crowd-control state, a
/// periodic heal, a heal on a creature or on a player that did not apply it) is left out.
fn reached_listed(reached reached: List(Reached)) -> List(#(Int, Listed)) {
  reached
  |> list.filter_map(fn(entry) {
    let listed = fn(place: Int, effect: Listed) {
      Ok(#(place, entry.unit_id, effect))
    }
    let by_row = fn(place: Int, row: lasting.LastingRow) {
      listed(
        place,
        cast_state.listed_by_row(effect_id: entry.effect.effect_id, row:),
      )
    }
    let without_row = fn(place: Int, delay_ms: Int, damage: Option(_)) {
      listed(
        place,
        cast_state.listed_without_row(
          effect_id: entry.effect.effect_id,
          delay_ms:,
          damage:,
        ),
      )
    }
    case entry.effect.kind, entry.product {
      spell_plan.StealthEffect(stealth: row), _ -> by_row(0, row.row)
      spell_plan.ProcEffect(proc: row), _ -> by_row(1, row.row)
      spell_plan.LastingEffect(lasting: row), _ -> by_row(2, row.row)
      spell_plan.ModifierEffect(modifier: row), _ -> by_row(3, row.row)
      spell_plan.ForcedMoveEffect(forced_move: row), _ ->
        without_row(4, row.delay_ms, None)
      spell_plan.StruckMoveEffect(struck_move: row), _ ->
        without_row(5, row.delay_ms, None)
      spell_plan.CooldownEffect(modifier: row), _ -> by_row(6, row.row)
      spell_plan.RemoveEffect(..), _ -> without_row(7, 0, None)
      spell_plan.HealEffect(..), Healing(healed:)
      | spell_plan.HealEffect(..), Described(healed:)
      ->
        without_row(
          8,
          healed.delay_ms,
          Some(cast_heal.heal_description(healed:)),
        )
      spell_plan.HealEffect(..), Plain
      | spell_plan.HealEffect(..), CooldownKept(..)
      | spell_plan.ProxyEffect(..), _
      | spell_plan.ReturnProxyEffect(..), _
      | spell_plan.GainEffect(..), _
      | spell_plan.RemoveStealthEffect(..), _
      | spell_plan.DespawnEffect(..), _
      | spell_plan.UnitStateEffect(..), _
      | spell_plan.DelayEffect(..), _
      | spell_plan.QuestAdvanceEffect(..), _
      | spell_plan.ChargeGiveEffect(..), _
      | spell_plan.SummonEffect(..), _
      | spell_plan.MountEffect(..), _
      | spell_plan.PetEffect(..), _
      | spell_plan.DismountEffect(..), _
      | spell_plan.ControlEffect(..), _
      -> Error(Nil)
    }
  })
  |> list.index_map(fn(entry, index) { #(entry, index) })
  |> list.sort(fn(a, b) {
    int.compare(a.0.0, b.0.0)
    |> order.break_tie(int.compare(a.1, b.1))
  })
  |> list.map(fn(entry) { #(entry.0.1, entry.0.2) })
}

/// The type 80 effects of a go taken off the units they aim at, in order: each takes
/// the matching casts of the caster off the unit, oldest first, and writes 0x811 or
/// 0x813 for each (`opcode.0x811`, `opcode.0x813`).
fn removed_by_go(
  cast cast: State,
  aimed aimed: Aimed,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  list.fold(
    cast_state.rows_reached(
      reached: aimed.reached,
      as_kind: spell_plan.as_remove,
    ),
    #(cast, []),
    fn(so_far, found) {
      let #(cast, effects) = so_far
      let #(entry, row) = found
      let unit_id = entry.unit_id
      let removals =
        lasting.removals(
          holds: cast_state.holds_on(cast:, unit_id:),
          selector: row.selector,
          count: row.count,
          unit_id:,
        )
      let #(cast, more) = cast_proc.apply_removals(cast:, removals:, now_ms:)
      #(cast, list.append(effects, more))
    },
  )
}

/// The end of the used unit that each row of the activation that ends it tells the map at the
/// cast's last go, each after the row's delay (`activate.UsedUnitDespawn`).
fn used_unit_ends(
  activating activating: Activating,
  now_ms now_ms: Int,
) -> List(Effect) {
  list.map(activating.despawns, fn(row) {
    UsedUnitDespawns(
      unit_id: activating.unit_id,
      went_at_ms: now_ms,
      delay_ms: row.delay_ms,
      end: row.end,
    )
  })
}

/// Whether an activate cast is a use of its unit: the creature's own activate cast always is,
/// and an item's cast only when its spell holds an Activate row, the effect that makes a use
/// (`Spell4Effects.effectType.7`).
fn makes_a_use(activating activating: Activating) -> Bool {
  !activating.by_item || activating.effects != []
}

/// The use an activate cast counts its QuestAdvanceObjective rows with (`quest_advance`): the
/// use of its unit, as `Activated` raises it, which an item's cast of a spell with no Activate
/// row does not raise (an item's use counts a unit only through that effect).
fn activation_counted_with(activating activating: Activating) -> AdvanceWith {
  use <- bool.guard(when: !makes_a_use(activating:), return: WithNothing)
  WithUse(
    unit_id: activating.unit_id,
    creature_id: activating.creature_id,
    spawn_id: activating.spawn_id,
    checklist_index: activating.checklist_index,
    alive_at_press: activating.alive_at_press,
    by_item: activating.by_item,
  )
}

/// The QuestAdvanceObjective rows a go applies to the caster, handed to the connection: a row
/// of no delay in one `QuestAdvanced` for all of them, and the rows of one delay on a timer of
/// that delay (`QuestAdvanceDue`), in the order the rows were reached. A row lands on the
/// caster by its aim (`spell_plan.lands_on_the_caster`); any other advances nothing, since
/// only the player's own quests advance. A row applies once per cast (`applied_once`).
/// Nothing cancels a timer once the go has applied the rows: the
/// cast's end, the caster's death and a removal leave it, and it is lost with the connection.
fn quest_advances_armed(
  cast cast: State,
  cast_id cast_id: Int,
  caster caster: Caster,
  aimed aimed: Aimed,
  live live: Live,
) -> #(State, List(Effect)) {
  let with = live.counted_with
  let #(cast, rows) =
    cast_state.rows_reached(
      reached: aimed.reached,
      as_kind: spell_plan.as_quest_advance,
    )
    |> list.map(fn(found) { found.1 })
    |> list.filter(fn(row) {
      spell_plan.lands_on_the_caster(
        aim: row.aim,
        primary_target_is_caster: live.primary_target == caster.unit_id,
      )
    })
    |> applied_once(cast:, cast_id:, live:, effect_id_of: fn(row) {
      row.effect_id
    })
  let delays =
    list.map(rows, fn(row) { row.delay_ms })
    |> list.unique
    |> list.sort(int.compare)
  list.fold(delays, #(cast, []), fn(so_far, delay_ms) {
    let #(cast, effects) = so_far
    let advances =
      list.filter(rows, fn(row) { row.delay_ms == delay_ms })
      |> list.map(fn(row) {
        objective_advance.Advance(
          quest_id: row.quest_id,
          objective_index: row.objective_index,
          amount: row.amount,
        )
      })
    case delay_ms > 0 {
      False -> #(cast, list.append(effects, [QuestAdvanced(advances:, with:)]))
      True -> {
        let #(cast, _, start) =
          cast_state.armed(
            cast:,
            due: QuestAdvanceDue(advances:, with:),
            after_ms: delay_ms,
          )
        #(cast, list.append(effects, [start]))
      }
    }
  })
}

/// The rows of a go that the cast has not applied at an earlier go, recorded as applied: a
/// QuestAdvanceObjective or ModifyAbilityCharges row listed by every phase of a multi-go
/// cast applies once (`Live.rows_applied_once`). The cast's current `Live` is read here, since
/// an earlier step of the same go can have changed it; a go that ended the cast has no `Live`
/// left, so the marks come from the one the go started with and nothing is written. No row
/// left writes nothing.
fn applied_once(
  rows rows: List(row),
  cast cast: State,
  cast_id cast_id: Int,
  live live: Live,
  effect_id_of effect_id_of: fn(row) -> Spell4EffectsId,
) -> #(State, List(row)) {
  let held = dict.get(cast.casts, cast_id)
  let marked = case held {
    Ok(held) -> held.rows_applied_once
    Error(Nil) -> live.rows_applied_once
  }
  let fresh =
    list.filter(rows, fn(row) { !set.contains(marked, effect_id_of(row)) })
  case fresh, held {
    [], _ | _, Error(Nil) -> #(cast, fresh)
    _, Ok(held) -> #(
      State(
        ..cast,
        casts: dict.insert(
          cast.casts,
          cast_id,
          Live(
            ..held,
            rows_applied_once: set.union(
              marked,
              set.from_list(list.map(fresh, effect_id_of)),
            ),
          ),
        ),
      ),
      fresh,
    )
  }
}

/// The ModifyAbilityCharges rows a go applies to the caster: each gives its count to the
/// ability of its base, and the number held is told (`ability_charges.give`). A row applies
/// once per cast (`applied_once`), only for a base the caster's book holds and has charge
/// data at its tier, and never in a creature's own activate cast: the row is aimed at the
/// caster, which there is the creature, so it gives no player's count (a guess: the client's
/// code for a give row is not read for a creature caster).
fn charges_given(
  cast cast: State,
  cast_id cast_id: Int,
  caster caster: Caster,
  aimed aimed: Aimed,
  live live: Live,
) -> #(State, List(Effect)) {
  use <- bool.guard(
    when: case live.activation {
      Some(Activating(by_item: False, ..)) -> True
      Some(Activating(by_item: True, ..)) | None -> False
    },
    return: #(cast, []),
  )
  let #(cast, rows) =
    cast_state.rows_reached(
      reached: aimed.reached,
      as_kind: spell_plan.as_charge_give,
    )
    |> list.map(fn(found) { found.1 })
    |> list.filter(fn(row) { list.contains(caster.book, row.base) })
    |> applied_once(cast:, cast_id:, live:, effect_id_of: fn(row) {
      row.effect_id
    })
  list.fold(rows, #(cast, []), fn(so_far, row) {
    let #(cast, written) = so_far
    case caster.charges_of(row.base) {
      Some(charges) if charges.most > 0 -> {
        let #(book, effects) =
          ability_charges.give(
            book: cast.charges,
            base: row.base,
            charges:,
            count: row.count,
          )
        let #(cast, more) =
          charge_effects(cast: State(..cast, charges: book), caster:, effects:)
        #(cast, list.append(written, more))
      }
      Some(_) | None -> #(cast, written)
    }
  })
}

/// The cooldown effects a go applies, each armed from this go: the effect of an
/// earlier go of the cast is armed again, its timers cancelled and started anew. A row
/// with no delay takes effect in this step and any other on a timer of its delay. A row
/// is kept for the cooldowns that start later when it is `cast_control.cooldown_kept`; a kept row is
/// dropped on a timer at the end of its lifetime, unless it never ends.
fn cooldowns_armed(
  cast cast: State,
  cast_id cast_id: Int,
  aimed aimed: Aimed,
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  list.fold(
    cast_state.rows_reached(
      reached: aimed.reached,
      as_kind: spell_plan.as_cooldown_modifier,
    ),
    #(cast, []),
    fn(so_far, found) {
      let #(cast, effects) = so_far
      let #(entry, row) = found
      let assert CooldownKept(kept:) = entry.product
        as "the reach stage tells each cooldown row whether it is kept"
      let #(cast, armed) =
        cooldown_row_armed(
          cast:,
          cast_id:,
          row:,
          kept:,
          longer_of_delay_and_duration:,
          now_ms:,
        )
      #(cast, list.append(effects, armed))
    },
  )
}

/// One cooldown row armed from this go: its earlier timers cancelled, its start applied
/// at once or on a timer of its delay, and, when it is kept and not until removed, its drop on
/// a timer at the end of its lifetime.
fn cooldown_row_armed(
  cast cast: State,
  cast_id cast_id: Int,
  row row: spell_plan.CooldownModifier,
  kept kept: Bool,
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let source = unit_properties.Source(cast_id:, effect_id: row.effect_id)
  let #(cast, cancels) = cast_state.cancel_source_timers(cast:, source:)
  let #(cast, starting) = case row.row.delay_ms > 0 {
    True -> {
      let #(cast, _, start) =
        cast_state.armed(
          cast:,
          due: CooldownModifierStarts(source:, modifier: row.modifier, kept:),
          after_ms: row.row.delay_ms,
        )
      #(cast, [start])
    }
    False ->
      cooldown_applied(cast:, source:, modifier: row.modifier, kept:, now_ms:)
  }
  let lifetime =
    lasting.lifetime_of(row: row.row, longer_of_delay_and_duration:)
  let #(cast, ending) = case kept, lifetime {
    True, Some(lifetime_ms) -> {
      let #(cast, _, start) =
        cast_state.armed(
          cast:,
          due: CooldownModifierEnds(source:),
          after_ms: lifetime_ms,
        )
      #(cast, [start])
    }
    True, None | False, _ -> #(cast, [])
  }
  #(cast, list.flatten([cancels, starting, ending]))
}

/// A cooldown effect takes effect: it is kept for the cooldowns that start later when
/// `kept`, and the running cooldowns it picks change. When one did, a press held for a
/// cooldown and the hold's repeat wait again for the new end (`waits_rearmed`).
fn cooldown_applied(
  cast cast: State,
  source source: unit_properties.Source,
  modifier modifier: cooldown.Modifier,
  kept kept: Bool,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let book = case kept {
    True -> cooldown.keep(book: cast.cooldowns, source:, modifier:)
    False -> cast.cooldowns
  }
  let changed = cooldown.modify(book:, modifier:, now_ms:)
  let cast = State(..cast, cooldowns: changed)
  case changed == book {
    True -> #(cast, [])
    False -> waits_rearmed(cast:, now_ms:)
  }
}

/// The wait of a press held for a cooldown's end and of the held ability's repeat is
/// worked out again after a cooldown moved: each timer is cancelled and started for the
/// new wait, which is a timer of 0 ms when the cooldown ended, so the step's own messages
/// go out first. The press waits for the end wherever it moves (the server's choice,
/// `cast.hold_repeat`).
fn waits_rearmed(
  cast cast: State,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, held) = case cast.held {
    Some(Held(resolution:, until: CooldownEnds, ..)) -> {
      let left =
        cast_cost.cooldowns_left(cast:, spell: resolution.spell, now_ms:)
      let #(cast, cancels) =
        cast_state.cancel_timers(cast:, matching: fn(due) { due == StartHeld })
      let #(cast, _, start) =
        cast_state.armed(
          cast:,
          due: StartHeld,
          after_ms: cast_cost.longest_left_ms(left:),
        )
      #(cast, list.append(cancels, [start]))
    }
    Some(Held(until: CastClears, ..)) | None -> #(cast, [])
  }
  let #(cast, repeating) = case cast.holding {
    Some(Holding(ability:, repeat_timer: Some(_), ..)) ->
      case
        cast_press.resolved_by_threshold(
          cast:,
          bag_spell: ability.spell4_id,
          ability:,
        )
      {
        Ok(resolution) -> {
          let #(cast, cancels) =
            cast_state.cancel_timers(cast:, matching: fn(due) {
              due == RepeatHeld
            })
          let #(cast, start) =
            repeat_after(
              cast:,
              wait_ms: cast_press.cooldown_wait_ms(
                cast:,
                spell: resolution.spell,
                now_ms:,
              ),
            )
          #(cast, list.append(cancels, start))
        }
        Error(Nil) -> #(cast, [])
      }
    Some(Holding(repeat_timer: None, ..)) | None -> #(cast, [])
  }
  #(cast, list.append(held, repeating))
}

/// The cooldown effects of the cast `cast_id` that a timer still waits to start, taken
/// effect as the caster's node ends by time, because a node lives at least as long as
/// every row's delay from the same go, so the row's start falls in the millisecond of
/// the node's end or before it. A node taken off, by a removal, a death or a leave, does
/// not apply them: the client's 0x811 or 0x7fe destroys the pending effect.
fn cooldowns_started_at_node_end(
  cast cast: State,
  cast_id cast_id: Int,
  spell spell: Spell,
  unit_ids unit_ids: List(Int),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(
    when: !list.contains(unit_ids, cast_state.caster_of(cast_id:)),
    return: #(cast, []),
  )
  list.fold(spell.effects, #(cast, []), fn(so_far, planned) {
    let #(cast, effects) = so_far
    case planned.kind {
      spell_plan.CooldownEffect(modifier: row) -> {
        let #(cast, started) =
          cooldown_row_started(cast:, cast_id:, row:, now_ms:)
        #(cast, list.append(effects, started))
      }
      spell_plan.ProxyEffect(..)
      | spell_plan.ReturnProxyEffect(..)
      | spell_plan.GainEffect(..)
      | spell_plan.LastingEffect(..)
      | spell_plan.RemoveEffect(..)
      | spell_plan.ModifierEffect(..)
      | spell_plan.ForcedMoveEffect(..)
      | spell_plan.StruckMoveEffect(..)
      | spell_plan.StealthEffect(..)
      | spell_plan.RemoveStealthEffect(..)
      | spell_plan.ProcEffect(..)
      | spell_plan.HealEffect(..)
      | spell_plan.ControlEffect(..)
      | spell_plan.DespawnEffect(..)
      | spell_plan.UnitStateEffect(..)
      | spell_plan.DelayEffect(..)
      | spell_plan.QuestAdvanceEffect(..)
      | spell_plan.ChargeGiveEffect(..)
      | spell_plan.SummonEffect(..)
      | spell_plan.MountEffect(..)
      | spell_plan.PetEffect(..)
      | spell_plan.DismountEffect(..) -> #(cast, effects)
    }
  })
}

/// One cooldown row whose start a timer still waits for: the timer is cancelled and the
/// start taken effect now; a row with no timer waiting has nothing to start.
fn cooldown_row_started(
  cast cast: State,
  cast_id cast_id: Int,
  row row: spell_plan.CooldownModifier,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let source = unit_properties.Source(cast_id:, effect_id: row.effect_id)
  let #(cast, cancels) =
    cast_state.cancel_timers(cast:, matching: fn(due) {
      due
      == CooldownModifierStarts(source:, modifier: row.modifier, kept: False)
    })
  case cancels {
    [] -> #(cast, [])
    [_, ..] -> {
      let #(cast, applied) =
        cooldown_applied(
          cast:,
          source:,
          modifier: row.modifier,
          kept: False,
          now_ms:,
        )
      #(cast, list.append(cancels, applied))
    }
  }
}

/// Where a go starts the children of a Proxy.
type ProxyAim {
  ProxyAim(
    /// The units the children start on.
    units: List(Int),
    /// The units among them that the child names as its player: the caster, when the child is
    /// truly started on it, and each other player, whom the caster must see when it starts.
    players: List(Int),
    /// The units among them that are the creature the press named.
    creatures: List(Int),
  )
}

/// The 0x7f4 of a go, told to the caster's client and to those that see the cast.
fn go_told(go go: spell_go.SpellGo) -> List(Effect) {
  [
    Send(frame: cast_frame.went_frame(go:)),
    Broadcast(news: unit_news.CastWent(go:)),
  ]
}

/// The units a go starts the children of a Proxy on: the caster for a Proxy aimed at the
/// caster, the player the press named for one aimed at the primary target (else the creature it
/// named, else the caster) and each unit the round Hit for one aimed at the area
/// (`cast_gate.other_hit_units` for `spell_plan.OnEachOtherStruck`), with the units among them that are
/// players the caster must see (the player the press named, each ally the round hit) and the
/// creature the press named. A Proxy aimed at each ally also starts on the caster when the
/// area counted it, and one aimed at each ally and the primary target on both, once each.
fn proxy_aim(
  proxy proxy: Proxy,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
) -> ProxyAim {
  case proxy.target {
    spell_plan.OnCaster ->
      ProxyAim(
        units: [caster.unit_id],
        players: [caster.unit_id],
        creatures: [],
      )
    spell_plan.OnPrimaryTarget -> primary_aim(caster:, live:)
    spell_plan.OnEachStruck ->
      ProxyAim(
        units: cast_gate.hit_units(struck:),
        players: cast_gate.hit_players(struck:),
        creatures: [],
      )
    spell_plan.OnEachOtherStruck -> {
      let units =
        cast_gate.other_hit_units(struck:, primary_target: live.primary_target)
      ProxyAim(
        units:,
        players: list.filter(cast_gate.hit_players(struck:), list.contains(
          units,
          _,
        )),
        creatures: [],
      )
    }
    spell_plan.OnEachAlly -> {
      let units = allies_of(proxy:, caster:, live:, struck:)
      ProxyAim(units:, players: units, creatures: [])
    }
    spell_plan.OnEachAllyAndPrimaryTarget -> {
      let primary = primary_aim(caster:, live:)
      let units =
        list.unique(list.append(
          primary.units,
          allies_of(proxy:, caster:, live:, struck:),
        ))
      // The caster as the primary target is named as an ally is, as `allies_of` says.
      let players =
        list.filter(units, fn(unit_id) {
          !list.contains(primary.creatures, unit_id)
        })
      ProxyAim(units:, players:, creatures: primary.creatures)
    }
  }
}

/// The primary target as a Proxy's child takes it: the player the press named, else the
/// creature it named, else the caster. The child names the caster as its player only when the
/// cast is truly on the caster (`press_target_of`); else it borrows it as a stand-in.
fn primary_aim(caster caster: Caster, live live: Live) -> ProxyAim {
  ProxyAim(
    units: [
      cast_state.named_unit(
        caster: caster.unit_id,
        player: live.named_player,
        creature: live.named_creature,
      ),
    ],
    players: option.values([press_target_of(live:, caster:)]),
    creatures: case live.named_player {
      Some(_) -> []
      None -> option.values([live.named_creature])
    },
  )
}

/// Each ally the go's round hit, and the caster when the area counted it and no Proxy of its
/// own starts its child. The caster counted as one of the area's units is named as an ally is,
/// so its child's rows aimed at the primary target land on it.
fn allies_of(
  proxy proxy: Proxy,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
) -> List(Int) {
  let own = case
    cast_gate.caster_counted(struck:)
    && !started_on_the_caster_too(proxy:, holder: live.spell)
  {
    True -> [caster.unit_id]
    False -> []
  }
  list.append(cast_gate.hit_players(struck:), own)
}

/// `proxy_aim` as this go of the cast takes it. A Proxy that acts once on each ally
/// (`spell_plan.acts_once_on_each_ally`) leaves out each unit an earlier go of the cast
/// started it on, and is `Error(Nil)` when that leaves none, so that it gives the go nothing.
fn aim_at_this_go(
  proxy proxy: Proxy,
  caster caster: Caster,
  live live: Live,
  struck struck: List(Struck),
) -> Result(ProxyAim, Nil) {
  let aim = proxy_aim(proxy:, caster:, live:, struck:)
  use <- bool.guard(!once_on_each(proxy:, holder: live.spell), Ok(aim))
  let fresh =
    list.filter(aim.units, fn(unit_id) {
      !set.contains(live.allies_started, #(proxy.effect_id, unit_id))
    })
  case fresh, aim.units {
    [], [_, ..] -> Error(Nil)
    _, _ -> Ok(ProxyAim(..aim, units: fresh))
  }
}

/// Whether `proxy`, of the spell `holder`, starts its child once on each of its units in the
/// whole cast.
fn once_on_each(proxy proxy: Proxy, holder holder: Spell) -> Bool {
  case proxy.target {
    spell_plan.OnEachAlly | spell_plan.OnEachAllyAndPrimaryTarget ->
      spell_plan.acts_once_on_each_ally(spell: holder)
    spell_plan.OnCaster
    | spell_plan.OnPrimaryTarget
    | spell_plan.OnEachStruck
    | spell_plan.OnEachOtherStruck -> False
  }
}

/// The cast's memory of the units a go started the child of `proxy` on (`Live.allies_started`),
/// for a Proxy that acts once on each.
fn remembered(
  cast cast: State,
  cast_id cast_id: Int,
  proxy proxy: Proxy,
  started started: List(Int),
) -> State {
  case dict.get(cast.casts, cast_id) {
    Error(Nil) -> cast
    Ok(live) -> {
      use <- bool.guard(!once_on_each(proxy:, holder: live.spell), cast)
      let allies_started =
        list.fold(started, live.allies_started, fn(known, unit_id) {
          set.insert(known, #(proxy.effect_id, unit_id))
        })
      State(
        ..cast,
        casts: dict.insert(cast.casts, cast_id, Live(..live, allies_started:)),
      )
    }
  }
}

/// Whether the row of `proxy`, aimed at each ally, is aimed at the caster too, by a Proxy of
/// its own in `holder`, which starts the caster's child.
fn started_on_the_caster_too(proxy proxy: Proxy, holder holder: Spell) -> Bool {
  list.any(
    spell_plan.payloads(spell: holder, as_kind: spell_plan.as_proxy),
    fn(other) {
      other.effect_id == proxy.effect_id && other.target == spell_plan.OnCaster
    },
  )
}

/// The children of a Proxy on the units `targets`, each the named spell as a child cast
/// of `parent` with `root` as its root, counting its quest rows with `counted_with` and
/// reading the item's value `from`: a go gives the caster for a Proxy aimed at the caster,
/// the player the press named for one aimed at the primary target (the caster when no
/// player was named) and each Hit unit of the round for one aimed at the area (none for a
/// deflect), and a tick of a Proxy aimed at the area gives the units found inside it.
/// `players` are the units among `targets` that the child is truly started on as a player: the
/// caster for a Proxy aimed at the caster, the player the cast is aimed at for one aimed at the
/// primary target, and each ally the round hit for one aimed at the area. A child on one of
/// them carries it as its named player (`Live.named_player`); a child on a creature, on a
/// struck unit or on a stand-in carries none. A Proxy
/// behind a target gate starts a child on a unit only when
/// the gate passes against that unit, once for each unit, in the order of the units, each
/// check taking the rolls its gate needs (`cast_tick.target_gate`); the rolls left follow the
/// effects, and after them the units a child was started on.
fn children(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  proxy proxy: Proxy,
  targets targets: List(Int),
  players players: List(Int),
  creatures creatures: List(Int),
  root root: Spell4Id,
  parent parent: Spell4Id,
  counted_with counted_with: AdvanceWith,
  from from: Option(PressedFrom),
  fired fired: Bool,
  placed placed: Option(Place),
  subject subject: prerequisite.Subject,
  poses poses: Dict(Int, area.Pose),
  indexes indexes: Dict(Int, Int),
  units units: Dict(Int, prerequisite.FirstUnit),
  rolls rolls: List(Int),
) -> #(State, List(Effect), List(Int), List(Int)) {
  list.fold(targets, #(cast, [], rolls, []), fn(so_far, primary_target) {
    let #(cast, effects, rolls, started) = so_far
    let #(gate, rolls) =
      cast_tick.target_gate(
        cast:,
        proxy:,
        caster:,
        primary_target:,
        subject:,
        poses:,
        indexes:,
        units:,
        rolls:,
      )
    case gate {
      Starts -> {
        let #(cast, more) =
          child(
            cast:,
            caster:,
            now_ms:,
            proxy:,
            root:,
            parent:,
            primary_target:,
            named_player: case list.contains(players, primary_target) {
              True -> Some(primary_target)
              False -> None
            },
            named_creature: case list.contains(creatures, primary_target) {
              True -> Some(primary_target)
              False -> None
            },
            counted_with:,
            from:,
            fired:,
            placed:,
          )
        #(cast, list.append(effects, more), rolls, [primary_target, ..started])
      }
      GateFails -> #(cast, effects, rolls, started)
      CannotTell(why:) -> #(
        cast,
        list.append(effects, [Log(level: LogDebug, text: why)]),
        rolls,
        started,
      )
    }
  })
}

/// One child of a Proxy: it starts at once for no delay, else after it from a timer
/// of its own. The Proxy's gate has passed at the go (`cast_gate.proxy_gates`).
fn child(
  cast cast: State,
  caster caster: Caster,
  now_ms now_ms: Int,
  proxy proxy: Proxy,
  root root: Spell4Id,
  parent parent: Spell4Id,
  primary_target primary_target: Int,
  named_player named_player: Option(Int),
  named_creature named_creature: Option(Int),
  counted_with counted_with: AdvanceWith,
  from from: Option(PressedFrom),
  fired fired: Bool,
  placed placed: Option(Place),
) -> #(State, List(Effect)) {
  case proxy.delay_ms > 0 {
    False ->
      child_started(
        cast:,
        caster:,
        now_ms:,
        spell: proxy.spell,
        root:,
        parent:,
        primary_target:,
        named_player:,
        named_creature:,
        counted_with:,
        from:,
        fired:,
        placed:,
      )
    True -> {
      let #(cast, _, start) =
        cast_state.armed(
          cast:,
          due: StartChild(
            root:,
            parent:,
            primary_target:,
            named_player:,
            named_creature:,
            proxy:,
            counted_with:,
            from:,
            fired:,
            placed:,
          ),
          after_ms: proxy.delay_ms,
        )
      #(cast, [start])
    }
  }
}

/// A live cast ends: 0x7fe to the caster and the map, and the cast is no
/// longer live nor the caster's current cast. A channel starts its cooldown here
/// too (`0x14053e1b0`), and a stage that closes its ability's threshold does that
/// after its 0x7fe.
fn finish(
  cast cast: State,
  cast_id cast_id: Int,
  live live: Live,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, ticks) = cast_tick.ticks_all_dropped(cast:, cast_id:)
  let #(cast, closed) = finish_steps(cast:, cast_id:, live:, now_ms:)
  #(
    cast_proc.standing_cleared(cast:, cast_id:),
    list.flatten([
      ticks,
      cast_tick.finished_effects(cast_id:),
      closed,
    ]),
  )
}

/// Every step of a live cast's end but its 0x7fe: the cast is no longer live nor the
/// caster's current cast, a channel starts its cooldown (`0x14053e1b0`), and a stage
/// that closes its ability's threshold does that, with what the close writes.
fn finish_steps(
  cast cast: State,
  cast_id cast_id: Int,
  live live: Live,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let cast =
    State(
      ..cast,
      casts: dict.delete(cast.casts, cast_id),
      current: case cast.current == Some(cast_id) {
        True -> None
        False -> cast.current
      },
    )
  let cast = case live.spell.method, live.spell.cooldown_phase {
    spell_plan.Channeled, _ -> start_cooldown(cast:, spell: live.spell, now_ms:)
    spell_plan.Multiphase, Some(phase) if live.gone > phase ->
      start_cooldown(cast:, spell: live.spell, now_ms:)
    spell_plan.Multiphase, _ -> cast
    spell_plan.Normal, _
    | spell_plan.PressHold, _
    | spell_plan.ChanneledField, _
    | spell_plan.ClientSideInteraction, _
    | spell_plan.RapidTap, _
    | spell_plan.ChargeRelease, _
    | spell_plan.Transactional, _
    | spell_plan.OtherMethod(..), _
    -> cast
  }
  let #(cast, closed) = case live.stage_of, live.closes_threshold {
    Some(ability), True -> close_threshold(cast:, ability:, now_ms:)
    Some(_), False | None, True | None, False -> #(cast, [])
  }
  // A craft that ends before its last go (a cancel, an interrupt, the caster's death) tells the
  // client it made nothing, so the craft the client keeps pending clears. A grid finish tells
  // the character it broke, and the client nothing: its craft stays.
  let gone_for_good = live.gone >= spell_plan.go_count(spell: live.spell)
  let unfinished = case live.pressed, gone_for_good {
    Some(Craft(schematic_id:, ..)), False ->
      list.map(craft_spell.failed_frames(schematic_id:), fn(frame) {
        Send(frame:)
      })
    Some(GridFinish(client_cast_id:, ..)), False -> [
      FinishTold(cast: craft_spell.FinishCast(
        client_cast_id:,
        event: craft_spell.Broke,
      )),
    ]
    Some(Craft(..)), True
    | Some(GridFinish(..)), True
    | Some(QuestButton), _
    | Some(Recall(..)), _
    | Some(Escape), _
    | Some(RapidTransport(..)), _
    | Some(GoTo(..)), _
    | Some(Item(..)), _
    | None, _
    -> []
  }
  #(cast, list.append(closed, unfinished))
}

/// A live cast that has gone for the last time ends, or lingers when a node of it
/// still has life: every step of its end runs, and only its 0x7fe waits until its
/// last node ends (`cast.target_node_end`). A node whose life is over when the cast
/// starts to linger is written 0x811 at once. A standing spell's cast lingers even
/// when no node of it lives, so it ends with no 0x7fe, and only when its last node is
/// taken off.
fn finish_or_linger(
  cast cast: State,
  cast_id cast_id: Int,
  live live: Live,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(ended, kept) =
    cast_tick.ended_and_kept(nodes: live.nodes, ticking: live.ticking, now_ms:)
  // A field lingers until its aura ends, also with no node left.
  let stays =
    cast_state.is_standing(cast:, cast_id:)
    || dict.has_key(cast.fields, cast_id)
  case kept, stays {
    [], False -> finish(cast:, cast_id:, live:, now_ms:)
    [], True | [_, ..], _ -> {
      let #(cast, closed) = finish_steps(cast:, cast_id:, live:, now_ms:)
      let cast =
        State(
          ..cast,
          lingering: dict.insert(
            cast.lingering,
            cast_id,
            Lingering(
              spell: live.spell,
              root: live.root,
              started_ms: live.started_ms,
              primary_target: live.primary_target,
              nodes: dict.from_list(kept),
              ticking: live.ticking,
              handed_down: cast_state.handed_down(live:),
              named_creature: live.named_creature,
              fired: live.fired,
              placed: live.placed,
            ),
          ),
        )
      let #(cast, ticks) =
        cast_tick.ticks_dropped_on(
          cast:,
          cast_id:,
          unit_ids: cast_state.sorted_units(ended),
        )
      let #(cast, armed) = cast_tick.rearmed(cast:, cast_id:, now_ms:)
      let expired = case ended {
        [] -> []
        [_, ..] ->
          cast_tick.targets_removed_effects(
            cast_id:,
            unit_ids: cast_state.sorted_units(ended),
            destroyed: False,
          )
      }
      #(cast, list.flatten([ticks, expired, armed, closed]))
    }
  }
}

/// The units of the go that are given what it gives under the spell's `holder_persistence`:
/// none when the caster would fail it, since the whole cast would end at once, else every unit
/// but those that would, and but the players that hold a change of this spell from the caster.
/// Those keep the one they hold and are told nothing, so a tick of Power Link's 79787 reaches
/// only who lacks the bonus. No row of such a spell has a factor, so what is held is what the
/// go would give.
fn held_struck(
  cast cast: State,
  caster caster: Caster,
  spell spell: Spell,
  struck struck: List(Struck),
) -> List(Struck) {
  use <- bool.guard(when: spell.holder_persistence == None, return: struck)
  let subject = cast_tick.subject_of(cast:, caster:)
  let holds = fn(unit_id) {
    cast_persist.holds_under(spell:, cast:, caster:, subject:, unit_id:)
  }
  use <- bool.guard(when: !holds(caster.unit_id), return: [])
  list.filter(struck, fn(one) {
    holds(one.unit_id)
    && !cast_state.holds_spell_on_player(
      cast:,
      unit_id: one.unit_id,
      spell4_id: spell.spell4_id,
    )
  })
}

/// A field's look is due: it asks who is inside, or ends the cast when its aura is over.
fn field_look_due(
  cast cast: State,
  cast_id cast_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.fields, cast_id) {
    Error(Nil) -> #(cast, [])
    Ok(field) ->
      case option.map(field.ends_ms, fn(ends_ms) { now_ms >= ends_ms }) {
        Some(True) -> field_over(cast:, cast_id:, now_ms:)
        Some(False) | None -> #(cast, [
          FindFieldUnits(asked: FieldAsked(
            cast_id:,
            spell4_id: field.live.spell.spell4_id,
            phase: field.phase,
            primary_target: field.live.primary_target,
            started_at: field.live.started_at,
            primary_pose: field.primary_pose,
          )),
        ])
      }
  }
}

/// The aura of the field's cast is over, so the cast ends, live or lingering.
fn field_over(
  cast cast: State,
  cast_id cast_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case cast_ended_by_id(cast:, cast_id:, now_ms:) {
    Ok(ended) -> ended
    Error(Nil) -> cast_field.over(cast:, cast_id:)
  }
}

/// The units inside the area of the field `asked` names, in the area's order, and the places
/// it holds. A unit that holds the field and is inside keeps its place, one that is not found
/// loses its change, and each free place goes to the next unit inside. The caster's record is
/// made only when somebody newly holds the field, since most looks find nobody new.
pub fn field_looked(
  cast cast: State,
  caster caster: fn() -> Caster,
  asked asked: FieldAsked,
  inside inside: List(Int),
  places places: Int,
  now now: Now,
) -> #(State, List(Effect)) {
  let cast_id = asked.cast_id
  let now_ms = now.monotonic_ms
  case dict.get(cast.fields, cast_id) {
    Error(Nil) -> #(cast, [])
    Ok(field) -> {
      let holders = cast_field.holders(cast:, cast_id:, field:)
      let #(stay, gone) = list.partition(holders, list.contains(inside, _))
      // The rank of each unit is read only when a place is free.
      let newcomers = case int.max(places - list.length(stay), 0) {
        0 -> []
        free ->
          list.filter(inside, fn(unit_id) {
            !list.contains(holders, unit_id)
            && !cast_field.outranked(
              cast:,
              cast_id:,
              spell: field.live.spell,
              started_ms: field.live.started_ms,
              unit_id:,
            )
          })
          |> list.take(free)
      }
      let #(cast, left) =
        list.fold(gone, #(cast, []), fn(so_far, unit_id) {
          let #(cast, effects) = so_far
          let #(cast, more) =
            cast_field.left(cast:, cast_id:, unit_id:, now_ms:)
          #(cast, list.append(effects, more))
        })
      let #(cast, given) =
        field_given(cast:, caster:, cast_id:, newcomers:, now_ms:)
      case dict.get(cast.fields, cast_id) {
        Error(Nil) -> #(cast, list.append(left, given))
        Ok(field) -> {
          let #(cast, looks) =
            cast_field.look_armed(
              cast:,
              cast_id:,
              ends_ms: field.ends_ms,
              now_ms:,
            )
          #(cast, list.flatten([left, given, looks]))
        }
      }
    }
  }
}

/// The followed rows of the field start on the units that newly hold it, with a 0x7f4 of the
/// same go that names them and marks each: the field's area chose them. Nothing else of the go
/// happens again: no cost, cooldown, gain or child.
fn field_given(
  cast cast: State,
  caster caster: fn() -> Caster,
  cast_id cast_id: Int,
  newcomers newcomers: List(Int),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.fields, cast_id), newcomers {
    Error(Nil), _ | _, [] -> #(cast, [])
    Ok(field), [_, ..] -> {
      let caster = caster()
      let live = field.live
      let spell = live.spell
      let followed = spell_plan.followed_rows(spell:)
      let struck =
        list.map(newcomers, fn(unit_id) {
          Hit(
            unit_id:,
            unit: case unit_id == caster.unit_id {
              True -> HitCaster(heals: [])
              False -> HitOtherPlayer(heals: [])
            },
            descriptions: [],
            controls: [],
            armor_removed: 0,
            ticking: [],
          )
        })
      let subject = cast_tick.subject_of(cast:, caster:)
      let #(Applied(passed:), _, _) =
        cast_control.lasting_applied(
          spell:,
          phase: field.phase,
          spent: live.spent,
          subject:,
          told: fn(_) { False },
          rolls: [],
        )
      let aimed =
        aimed_with_nodes_left_out(
          applied: Applied(
            passed: list.filter(passed, fn(planned) {
              list.contains(followed, planned.effect_id)
            }),
          ),
          caster:,
          live:,
          struck:,
          gates_passed: dict.new(),
          phase: field.phase,
          restricting: [],
          target_verdict: cast_tick.target_verdict_on(
            cast:,
            caster:,
            subject:,
            poses: dict.new(),
            indexes: dict.new(),
            units: dict.new(),
          ),
          rolls: [],
          heal_rolls: [],
          node_left_out: dict.new(),
          now_ms:,
        )
      let aimed =
        Aimed(
          ..aimed,
          units: list.filter(aimed.units, fn(entry) {
            list.contains(newcomers, entry.0)
          }),
          reached: list.filter(aimed.reached, fn(entry) {
            list.contains(newcomers, entry.unit_id)
          }),
        )
      let told = case aimed.units {
        [] -> []
        [_, ..] -> {
          let went =
            cast_frame.go_message(
              cast_id:,
              phase: field.phase,
              place: place_of(placed: live.placed, caster:),
              area_effects: set.new(),
              in_area: newcomers,
              struck: struck_listed(
                struck:,
                listed: aimed.units,
                node_left_out: dict.new(),
              ),
              listed: aimed.units,
            )
          go_told(go: went)
        }
      }
      let #(cast, given) =
        cast_proc.nodes_given(
          cast:,
          cast_id:,
          aimed:,
          struck:,
          left_out: [],
          now_ms:,
        )
      let #(cast, never_held) =
        cast_proc.procs_held(cast:, cast_id:, caster:, aimed:)
      let #(cast, modifying) =
        cast_control.modifiers_armed(
          cast:,
          cast_id:,
          caster:,
          passed_in: cast_state.passed_in_of(live:),
          aimed:,
          struck:,
          spell:,
          press_target: press_target_of(live:, caster:),
          started_ms: live.started_ms,
          now_ms:,
        )
      let cast = case list.contains(newcomers, caster.unit_id) {
        False -> cast
        True ->
          State(
            ..cast,
            fields: dict.insert(
              cast.fields,
              cast_id,
              Field(..field, holds_caster: True),
            ),
          )
      }
      let #(cast, armed) = cast_tick.rearmed(cast:, cast_id:, now_ms:)
      #(cast, list.flatten([told, given, never_held, modifying, armed]))
    }
  }
}

/// The player `unit_id` died or left sight: each field that holds something on it takes its
/// whole node, so a later look gives the change again to the unit that is alive and inside.
pub fn fields_let_go(
  cast cast: State,
  unit_id unit_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let removals =
    dict.to_list(cast.fields)
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    |> list.filter_map(fn(entry) {
      let #(cast_id, field) = entry
      let holds =
        unit_id != cast_state.caster_of(cast_id)
        && {
          list.contains(cast_field.holders(cast:, cast_id:, field:), unit_id)
          || result.map(cast_state.holder_of(cast:, cast_id:), fn(holder) {
            dict.has_key(holder.nodes, unit_id)
          })
          == Ok(True)
        }
      case holds {
        True -> Ok(lasting.NodeOff(cast_id:, unit_id:))
        False -> Error(Nil)
      }
    })
  cast_proc.apply_removals(cast:, removals:, now_ms:)
}

/// The unit `unit_id` left the client of the caster: each field lets go of it at once, and its
/// nodes are dropped (genesis_prime/unit/cast/proc `unit_removed`). A change told while the two
/// leave each other's sight reaches nobody, so a unit that is back before the field's next look
/// is given the change again by that look.
pub fn unit_lost(
  cast cast: State,
  unit_id unit_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(cast, left) = fields_let_go(cast:, unit_id:, now_ms:)
  let #(cast, removed) = cast_proc.unit_removed(cast:, unit_id:, now_ms:)
  #(cast, list.append(left, removed))
}

/// What a lasting cast does not hold.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Casting",
      missing: "The prerequisite of a Proxy with a delay is asked at the go and not when the delay has run, so a condition that an earlier child of the same cast meets fails: the Stalker's Tactical Retreat (Spell4 38912) gives its 2 s of stealth, and its row 180893 never starts the lasting stealth (Spell4 38784).",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A switch of action set or of stance does not end a toggle the player pressed: Power Link stays on, with its bonus on the party members inside, until it is pressed again, Kinetic Energy runs low, or the Warrior dies or leaves. Whether the client expects the switch to end it is not known.",
    ),
    gap.Entry(
      area: "Spells",
      missing: "347 Spell4 rows aimed at the primary target alone have only each-target visuals: no row marks the primary target, so none of those visuals plays on it.",
    ),
    gap.Entry(
      area: "Unit create",
      missing: "Neither a cast listed in a unit create nor the go of a held cast marks a unit: a viewer who arrives late misses a lasting visual filed for each target, and one told of a held cast at its go, who sees the holder and not the caster, misses its each-target visuals.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A Proxy aimed at the primary target of a cast on a struck unit or on a proc's creature starts its child on the caster, not on that unit, and the child's property and Proc rows aimed at the primary target (targetFlags 2) change nobody: Frenzy's Mitigation debuff (Spell4 83487, row 220682) is not given. A proc aimed at the other unit that the caster's heal on itself fires names no unit either, so the caster does not get such rows of its spell: the Esper AMP spell 57159's Defense (row 136315) is not given.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "Personal Defense Unit gives no absorb when its Defense runs out (text 419979; row 117263 of Spell4 49506): the plans of Spell4 44471, 55723 and 55729 do not hold that spell.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A Proxy with no tickTime aimed at each struck unit or ally starts its child only where its go struck one, so a go that strikes nobody starts none: Mortar Strike (Spell4 41543, child 41457) does not burst at its maximum range with nobody struck.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A field's Proxy with no tickTime starts its child at the go alone, also when its row lasts until removed, so a unit that walks in later gets nothing of it: Defense Grid tier 9 (row 137988 of Spell4 57685) and Recursive Matrix tiers 5 to 9 (Spell4 55099 to 55103), whose children have durations of their own.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A periodic Proxy aimed at the caster starts its child at each tick without reading the target apply prerequisite of its row, which 5 of the client's periodic Proxy rows aimed at the caster hold (36 more, aimed at the area, hold one too); none aimed at the primary target does.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "An absorb or a type 11 row aimed at another player lands nothing when it has a delay, which no ability row has and which would need a start timer of its own, or when it lasts until removed in a spell that is no aura or in an aura that ends at or before the go, which leaves it no end.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A row aimed at a dead player the caster's picture still shows is listed in the go and told to that player, which refuses it: nothing asks the player first.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A target apply prerequisite on an absorb or a type 11 row aimed at another player reads what the caster's picture shows of that player, not the player's own state.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A viewer that arrives after a cast starts is told it by a unit create, whose entry has no item level, so the client reads that cast's buff tooltip at its own player's level, as for a cast of no item; a held cast of another player is told item level 0 for the same reason.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A proc held on an ally by a cast pressed from an item starts a child that reads no item's value and tells item level 0, because the entry held on an ally keeps no item; no cast of an item holds a Proc row on another player in the client's tables.",
    ),
    gap.Entry(
      area: "Buff cancel",
      missing: "A click on a buff another caster cast ends nothing: the server holds that cast in the caster's state, and nothing carries an end from one unit to another.",
    ),
    gap.Entry(
      area: "Buff cancel",
      missing: "A click ends only the player's own node of the cast, which is bezgelor's value and a marked guess, so the nodes of the cast on other units stay; a click on the player's own buff shown on another unit's target frame, such as its heal over time on an ally, ends nothing.",
    ),
    gap.Entry(
      area: "Buff cancel",
      missing: "A click during a live channel ends only the node, as a click on a lingering cast does, which is the server's guess: the client reads no answer, so how the channel reacts is not settled.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "No missile times a drain: it shows and pays after its row's delay alone, so Nano Dart's (Spell4 39581, delay 0) does at the go, which is a guess.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "The struck creature tells its new health at the go, so its health bar falls before the number of a delayed drain shows.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A drain's extra hit is shown as a second drain line, which the client does not word multi-hits: message 0x247 of type 15 has no field for an extra hit.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "No player strikes another today, so what a player hurt by another player's drain is shown is not settled.",
    ),
  ]
}
