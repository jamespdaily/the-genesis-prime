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
////                                         CrowdControlEnded to the viewers (the creature
////                                         sends it at every end of its round that wrote
////                                         no go naming the id: the deadline, a leash, a
////                                         broken charge and its death)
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
////   full length (`GameFormula.1274`). The server sends no 0xC4, so the client shows no
////   breakout window and a stun lasts its full time; the breakout rule is not in the client
////   (`opcode.0xc4`), and the coverage measure lists it as a gap.
//// - **What a held state refuses.** The states the player holds join the ones its own casts
////   hold (`unit/state` `own_control`); the cast press refuses by them (`Caster.held`,
////   `cast/cost` `restricted`) and the movement rule drops a held player's moves
////   (`unit/movement/movement` `held`). Both are tested by test 20.
//// - **A forced move on a player carries no throw**: the client moves its own unit.
////
//// What happens at each deadline and process death (the test that shows each row is named):
////
//// | Event | What happens | Test |
//// |-------|--------------|------|
//// | A control's timer fires after its control ended (by `Unlisted`, a death or a leave) | `fired` finds no control of that number and changes nothing | 15 |
//// | The creature's round passes its deadline before the player's answer | The creature sends `Unlisted` for the ids it sent; the player ends the controls of those ids | 18 |
//// | `Unlisted` names an id the player holds no control for (the state ended, or the answer was a refusal) | Ignored | 18 |
//// | The creature dies, leashes or breaks its charge before the go that names an id is written | The creature sends `Unlisted` for each such id, answered or not; the player ends it at once | 23 |
//// | The creature's go named the id, then the creature dies or leashes | The player's timer ends the control with its 0x880 | 15 |
//// | Two creatures' states of one kind are held | Each ends by its own instance id | 19 |
//// | The creature's process crashes | The player's timer ends the control; nothing is told | none (a crash is not run) |
//// | The player is dead when the strike arrives | The answer lists no state; none is held | 24 |
//// | The player dies | `died` drops every control and cancels every timer; no 0x880 (the client clears its states at death) | 17 |
//// | The player leaves the map or the stay ends | `left` cancels every timer; the viewers' clients clear the states when the unit is removed | 22 |
//// | The player's connection dies | Its timers die with it; nothing is stored | 22 |
//// | A held stun, knockdown or root meets a cast press or a move | The press refuses with the client's result; the move is dropped | 20 |
//// | A state lands on a player that is casting | Guess: the cast runs on and the state refuses only the next press. The client ends no cast when a state takes hold (`cast.cc_state_lands`); ending it with 0x7f9 or 0x7fa and 0x7fe is the server's and is not chosen (`cast.cc_interrupt_result`) | none |
////
//// The whole path (creature, map relay, player's connection, client bytes) is the one
//// whole-server test of the step.

import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/combat/strike_tell.{
  type ControlLanded, type ControlTell,
}
import genesis_prime/shared/spell/held_controls
import genesis_prime/shared/unit/unit_news.{type News}
import genesis_prime/shared/unit/unit_properties
import gleam/list

/// The first timer id of this rule: the connection's timers are below it, the cast rule's
/// from 1000 (genesis_prime/unit/cast/state `first_timer`).
const first_timer = 100

/// How many timer ids this rule has: a control's number is wrapped into them, far more than
/// the controls a player holds at once.
const timer_count = 900

/// The states the player holds from other units' strikes (the controls of
/// genesis_prime/shared/spell/held_controls; the caster is not kept, so it is `Nil`).
pub opaque type State {
  State(held: held_controls.Held(Nil))
}

/// What the rule asks the connection to do, in order.
pub type Effect {
  /// 0x87f to the player's own client: the unit holds the state under the instance id.
  OwnHeld(state: CrowdControlState, instance_id: Int)
  /// 0x880 to the player's own client: the state under the instance id of the cast ended.
  OwnEnded(state: CrowdControlState, cast_id: Int, instance_id: Int)
  /// News of the player's unit for each viewer: `CrowdControlApplied` or `CrowdControlEnded`.
  ToViewers(news: News)
  /// The timer fires at this monotonic time in milliseconds: the control's own end time, the
  /// one source of when it ends; the connection turns it into a delay with its clock.
  StartTimer(timer: TimerId, ends_at_ms: Int)
  CancelTimer(timer: TimerId)
}

/// A player that holds no state of another unit's strike.
pub fn new() -> State {
  State(held: held_controls.new())
}

/// The states the player holds from other units' strikes, for the checks of what a held
/// state refuses (genesis_prime/unit/state `own_control`).
pub fn states(state state: State) -> List(CrowdControlState) {
  held_controls.states(state.held)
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
/// how long each lasts. Not decided: it lists none.
pub fn proposed(
  told _told: List(ControlTell),
  properties _properties: unit_properties.Properties,
  level _level: Int,
  now_ms _now_ms: Int,
) -> List(ControlLanded) {
  []
}

/// The states of a strike of the cast `cast_id` that the answer listed as landed become
/// controls, each with a timer ending at the `ends_at_ms` the answer gave it (a state that
/// ends until removed has none), its 0x87f and its viewers' news, in the order listed. Not
/// decided: it holds none.
pub fn hold(
  state state: State,
  cast_id _cast_id: Int,
  landed _landed: List(ControlLanded),
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The creature closed its round without a go that names the instance ids `instance_ids`
/// (the deadline passed before the player's answer, or the creature left, broke its charge
/// or died): each control of those ids ends now, in the order held. An id no control has is
/// ignored. Not decided: none ends.
pub fn unlisted(
  state state: State,
  instance_ids _instance_ids: List(Int),
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The timer of a control fired: that control ends, as `unlisted` ends one. A timer whose
/// control is gone does nothing. Not decided: none ends.
pub fn fired(
  state state: State,
  timer _timer: TimerId,
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The player died: every control is dropped and its timer cancelled, with no 0x880 (the
/// client clears the states of a dead unit). Not decided: none is dropped.
pub fn died(state state: State) -> #(State, List(Effect)) {
  #(state, [])
}

/// The timers to cancel as the stay ends: the timer of each control held.
pub fn left(state state: State) -> List(TimerId) {
  held_controls.controls(state.held)
  |> list.filter(held_controls.has_timer)
  |> list.map(fn(control) { timer_of(number: control.number) })
}
