//// The crowd-control states a creature's strike puts on a player: the rule of the player's
//// connection (genesis_prime/unit/life/life) that takes the states a strike carries,
//// holds each for its time, tells the player's own client and the player's viewers when
//// one takes hold and ends, and ends one the creature's round did not list. A state the
//// player's own casts hold is the cast rule's (genesis_prime/unit/cast/state
//// `restrictions`); this one holds the states of another unit's strike.
////
//// ```
//// creature (genesis_prime/unit/creature/creature_fight)       player's connection (this rule)
//// Attacks(Strike(key, .., controls)) ─▶ `proposed`: each ControlTell becomes a ControlLanded
////                                         ending after the length the player's level and
////                                         properties give
////                                       the life's `struck` answers Landed(controls) when the
////                                         player is alive after the blows
////                                       `hold`: a Control per state, a timer each,
////                                         0x87f to the own client, CrowdControlApplied to the
////                                         viewers, then the answer goes to the creature
//// Unlisted(key, ids) ─────────────────▶ `unlisted`: each Control of those instance ids ends now:
////                                         timer cancelled, 0x880 to the own client,
////                                         CrowdControlEnded to the viewers
//// ... a control's timer ───────────────▶ `fired`: the same end, at the control's time
//// ... the player dies ─────────────────▶ `died`: every Control dropped, its timer cancelled
//// ... the stay ends ───────────────────▶ `left`: every timer cancelled
//// ```
////
//// - **Ownership.** The player's connection holds the states and their timers
////   (`unit/state.State.controls`); the creature holds the numbers it sent in a strike
////   (genesis_prime/unit/creature/creature_fight) and no more. The strike and `Unlisted`
////   travel creature, map, player, each hop with one sender, so the player lands a state
////   before it reads the `Unlisted` that ends it.
//// - **What the client shows.** The state shows with the go's 0x7f4 listing the effect with
////   its instance id, and 0x87f; it ends only by 0x880, the unit's death or its removal
////   (`opcode.0x87f`, `opcode.0x880`). A creature's strike is the go that lists the effect
////   with the instance id the creature gave it (genesis_prime/shared/spell/crowd_control
////   `instance_id`), so the 0x87f names that id.
//// - **A control's timer** is an id of its own (`timer_of`), made from the control's number
////   for the connection's life; `owns` tells the unit's timer dispatch which ids are this
////   rule's (genesis_prime/unit/unit_timer).
//// - **No state ends by itself on the player's client.** Every end the rule decides, except a
////   death and a leave, writes the 0x880 of the one control.
//// - **The length** is the row's durationTime scaled by the player's level, its CC Resilience
////   (property 64) and its CC Duration Modifier (property 165); a row with flag 2 keeps its
////   full length (`GameFormula.1274`). A stun's breakout (0xC4) is not decoded, so a stun
////   lasts its full time; the gap is stated where `proposed` is decided.
//// - **A forced move on a player carries no throw**: the client moves its own unit.
////
//// What happens at each deadline and process death:
////
//// | Event | What happens |
//// |-------|--------------|
//// | A control's timer fires after its control ended (by `Unlisted`, a death or a leave) | `fired` finds no control of that number and changes nothing |
//// | The creature's round passes its deadline before the player's answer | The creature sends `Unlisted` for the ids it sent; the player ends the controls of those ids |
//// | `Unlisted` names an id the player holds no control for (the state ended, or the answer was a refusal) | Ignored |
//// | The creature dies or leashes after the strike landed | The player's timer ends the control with its 0x880; no tell is needed |
//// | The creature's process dies | The same: the player's timer ends the control |
//// | The player dies | `died` drops every control and cancels every timer; no 0x880 (the client clears its states at death) |
//// | The player leaves the map or the stay ends | `left` cancels every timer; the viewers' clients clear the states when the unit is removed |
//// | The player's connection dies | Its timers die with it; nothing is stored |

import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/combat/strike_tell.{
  type ControlLanded, type ControlTell,
}
import genesis_prime/shared/unit/unit_news.{type News}
import genesis_prime/shared/unit/unit_properties
import gleam/list

/// The first timer id of this rule: the connection's timers are below it, the cast rule's
/// from 1000 (genesis_prime/unit/cast/state `first_timer`).
const first_timer = 100

/// How many timer ids this rule has: a control's number is wrapped into them, far more than
/// the controls a player holds at once.
const timer_count = 900

/// One state the player holds: the state, the cast the strike came from (the strike's cast
/// id, which its 0x880 names), the instance id the creature's go gave it, the monotonic
/// time it ends at in milliseconds, and its number for the connection's life, which its timer
/// is made from.
pub type Control {
  Control(
    number: Int,
    state: CrowdControlState,
    cast_id: Int,
    instance_id: Int,
    ends_at_ms: Int,
  )
}

/// The states the player holds from other units' strikes, and the number of its next
/// control.
pub opaque type State {
  State(controls: List(Control), next_number: Int)
}

/// What the rule asks the connection to do, in order.
pub type Effect {
  /// 0x87f to the player's own client: the unit holds the state under the instance id.
  OwnHeld(state: CrowdControlState, instance_id: Int)
  /// 0x880 to the player's own client: the state under the instance id of the cast ended.
  OwnEnded(state: CrowdControlState, cast_id: Int, instance_id: Int)
  /// News of the player's unit for each viewer: `CrowdControlApplied` or `CrowdControlEnded`.
  ToViewers(news: News)
  StartTimer(timer: TimerId, after_ms: Int)
  CancelTimer(timer: TimerId)
}

/// A player that holds no state of another unit's strike.
pub fn new() -> State {
  State(controls: [], next_number: 1)
}

/// The states the player holds from other units' strikes, for the checks of what a held
/// state refuses (genesis_prime/unit/state `own_control`).
pub fn states(state state: State) -> List(CrowdControlState) {
  list.map(state.controls, fn(control) { control.state })
}

/// Whether the timer is one of this rule's.
pub fn owns(timer timer: TimerId) -> Bool {
  let TimerId(number) = timer
  number >= first_timer && number < first_timer + timer_count
}

/// The timer of the control of number `number`.
pub fn timer_of(number number: Int) -> TimerId {
  TimerId(first_timer + number % timer_count)
}

/// The states `told` would put on a player of `level` with `properties`, each ending at its
/// length after `now_ms`: the strike's `controls` as the answer lists them. Whether they
/// land is the life's (a dead player and a killing blow land none), so this decides only
/// how long each lasts. Not yet decided: it lists none.
pub fn proposed(
  told _told: List(ControlTell),
  properties _properties: unit_properties.Properties,
  level _level: Int,
  now_ms _now_ms: Int,
) -> List(ControlLanded) {
  []
}

/// The states of a strike of the cast `cast_id` that the answer listed as landed become
/// controls, each with a timer, its 0x87f and its viewers' news, in the order listed. Not yet
/// decided: it holds none.
pub fn hold(
  state state: State,
  cast_id _cast_id: Int,
  landed _landed: List(ControlLanded),
  now_ms _now_ms: Int,
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The creature's round passed its deadline without the player's answer, and it sent the
/// instance ids `instance_ids`: each control of those ids ends now, in the order held. An id
/// no control has is ignored. Not yet decided: none ends.
pub fn unlisted(
  state state: State,
  instance_ids _instance_ids: List(Int),
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The timer of a control fired: that control ends, as `unlisted` ends one. A timer whose
/// control is gone does nothing. Not yet decided: none ends.
pub fn fired(
  state state: State,
  timer _timer: TimerId,
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The player died: every control is dropped and its timer cancelled, with no 0x880 (the
/// client clears the states of a dead unit). Not yet decided: none is dropped.
pub fn died(state state: State) -> #(State, List(Effect)) {
  #(state, [])
}

/// The timers to cancel as the stay ends: the timer of each control held.
pub fn left(state state: State) -> List(TimerId) {
  list.map(state.controls, fn(control) { timer_of(number: control.number) })
}
