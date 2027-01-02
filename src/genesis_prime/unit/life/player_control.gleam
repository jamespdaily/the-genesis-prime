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
////   (property 64) and its CC Duration Modifier (property 165) (`CCStateSetEffectLifetime`).
////   A row whose dataBits02 has flag 2 keeps its full durationTime on the client, so the tell
////   carries that flag (`keeps_full_length`) and the length is not scaled. The server sends no
////   0xC4, so the client shows no breakout
////   window and a stun lasts its full time; the breakout rule is not in the client
////   (`opcode.0xc4`), and `gaps` lists it.
//// - **A Snare** is held and shown like any state; the server applies no slow to the player's
////   speed, and `gaps` lists it.
//// - **What a held state refuses.** The states the player holds join the ones its own casts
////   hold (`unit/state` `own_control`); the cast press refuses by them (`Caster.held`,
////   `cast/cost` `restricted`) and the movement rule drops a held player's moves
////   (`unit/movement/movement` `held`). Both are tested by the two `a_held_stun_knockdown_or_root_` tests listed below.
//// - **A forced move on a player carries no throw**: the client moves its own unit.
////
//// What happens at each deadline and process death (the test that shows each row is named):
////
//// | Event | What happens | Test |
//// |-------|--------------|------|
//// | A control's timer fires after its control ended (by `Unlisted`, a death or a leave) | `fired` finds no control of that number and changes nothing | `a_held_state_ends_by_its_timer_with_a_0x880_and_a_crowd_control_ended_news_test` |
//// | The creature's round passes its deadline before the player's answer | The creature sends `Unlisted` for the ids it sent; the player ends the controls of those ids | `a_state_the_creature_never_listed_ends_at_once_on_unlisted_test` |
//// | `Unlisted` names an id the player holds no control for (the state ended, or the answer was a refusal) | Ignored | `a_state_the_creature_never_listed_ends_at_once_on_unlisted_test` |
//// | The creature dies, leashes or breaks its charge before the go that names an id is written | The creature sends `Unlisted` for each such id, answered or not; the player ends it at once | `a_creature_that_dies_before_its_answer_tells_unlisted_for_every_state_test` |
//// | The creature's go named the id, then the creature dies or leashes | The player's timer ends the control with its 0x880 | `a_held_state_ends_by_its_timer_with_a_0x880_and_a_crowd_control_ended_news_test` |
//// | Two creatures' states of one kind are held | Each ends by its own instance id | `two_states_of_the_same_kind_from_two_creatures_each_end_by_their_own_instance_test` |
//// | The creature's process crashes | The player's timer ends the control; nothing is told | none (a crash is not run) |
//// | The player is dead when the strike arrives | The answer lists no state; none is held | `a_dead_player_takes_no_state_test` |
//// | The player dies | `died` drops every control and cancels every timer; no 0x880 (the client clears its states at death) | `a_player_that_dies_holding_a_state_clears_it_with_no_0x880_test` |
//// | The player leaves the map or the stay ends | `left` cancels every timer; the viewers' clients clear the states when the unit is removed | `a_state_ends_with_the_connection_and_leaves_no_timer_test` |
//// | The player's connection dies | Its timers die with it; nothing is stored | `a_state_ends_with_the_connection_and_leaves_no_timer_test` |
//// | A held stun, knockdown or root meets a cast press or a move | The press refuses with the client's result; the move is dropped | `a_held_stun_knockdown_or_root_refuses_the_players_cast_with_the_clients_result_test`, `a_held_stun_knockdown_or_root_drops_the_players_move_and_another_state_lets_it_through_test` |
//// | A state lands on a player that is casting | Guess: the cast runs on and the state refuses only the next press. The client ends no cast when a state takes hold (`cast.cc_state_lands`); ending it with 0x7f9 or 0x7fa and 0x7fe is the server's and is not chosen (`cast.cc_interrupt_result`) | `a_cast_in_progress_runs_on_when_a_state_lands_test` |

import genesis_prime/data/gap
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/combat/strike_tell.{
  type ControlLanded, type ControlTell, ControlLanded,
}
import genesis_prime/shared/spell/held_controls
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_news.{type News}
import genesis_prime/shared/unit/unit_properties
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam_community/maths

/// The first timer id of this rule: the connection's timers are below it, the cast rule's
/// from 1000 (genesis_prime/unit/cast/state `first_timer`).
const first_timer = 100

/// UnitProperty2 row 64, RatingCCResilience: the rating a state's length is scaled by
/// (`CCStateSetEffectLifetime`).
const resilience_id = 64

/// UnitProperty2 row 165, CCDurationModifier: the base the length's factor starts from, 1.0
/// by default (`CCStateSetEffectLifetime`).
const modifier_id = 165

/// How many timer ids this rule has: a control's number is wrapped into them, far more than
/// the controls a player holds at once.
const timer_count = 800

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
/// delay and length after `now_ms`: the strike's `controls` as the answer lists them. Whether
/// they land is the life's (a dead player and a killing blow land none), so this decides only
/// how long each lasts. A state that lasts until removed has no end time.
pub fn proposed(
  told told: List(ControlTell),
  properties properties: unit_properties.Properties,
  level level: Int,
  now_ms now_ms: Int,
) -> List(ControlLanded) {
  let scaled = length_factor(properties:, level:)
  list.map(told, fn(control) {
    // A row whose dataBits02 has flag 2 keeps its full durationTime on the client.
    let factor = case control.keeps_full_length {
      True -> 1.0
      False -> scaled
    }
    let ends_at_ms = case control.row.lasts {
      lasts.UntilRemoved -> lasts.EndsUntilRemoved
      lasts.For(duration_ms:) ->
        lasts.EndsAtMs(
          ms: now_ms + control.row.delay_ms + length_of(duration_ms, factor),
        )
    }
    ControlLanded(tell: control, ends_at_ms:, interrupted: None)
  })
}

/// The share of its durationTime a state lasts on this unit: the client's
/// `CCStateSetEffectLifetime` with GameFormula 1274 (`CCStateSetEffectLifetime`). The
/// unit's CC Resilience (property 64) takes a percentage off, at most 40, from its
/// level-scaled rating; the CC Duration Modifier (property 165) is the base the percentage
/// comes off; the result stays between 0 and 2.
///
/// Guess: the branch compares the raw rating with 25, as the decompile reads. Above level 1
/// that makes the share jump from 0.12 percent at rating 24 to 11.2 at rating 25 (level 50) and
/// fall again, so a higher rating can lengthen a state; the client record calls the reading odd
/// and no run of the client's code has settled it (open question: whether the client compares
/// the rating times k with 25 instead). At level 1 both readings give the same lengths.
fn length_factor(
  properties properties: unit_properties.Properties,
  level level: Int,
) -> Float {
  let rating =
    unit_properties.value(properties, property: UnitProperty2Id(resilience_id))
  let modifier =
    unit_properties.value(properties, property: UnitProperty2Id(modifier_id))
  let per_rating = 50.0 /. int.to_float(int.max(level, 1)) *. 0.005
  let percent = case rating <. 25.0 {
    True -> per_rating *. rating
    False -> {
      let beyond = rating -. 25.0 /. per_rating
      maths.cos(beyond /. { 3500.0 +. beyond } *. maths.pi() *. 0.5)
      *. beyond
      *. per_rating
      +. 25.0
    }
  }
  float.clamp(modifier -. float.min(percent, 40.0) *. 0.01, min: 0.0, max: 2.0)
}

/// The length in milliseconds: the durationTime times the factor, rounded half up
/// (`trunc(x + 0.5)`).
fn length_of(duration_ms: Int, factor: Float) -> Int {
  float.truncate(int.to_float(duration_ms) *. factor +. 0.5)
}

/// The states of a strike of the cast `cast_id` that the answer listed as landed become
/// controls, each with a timer ending at the `ends_at_ms` the answer gave it (a state that
/// ends until removed has none), its 0x87f and its viewers' news, in the order listed.
pub fn hold(
  state state: State,
  cast_id cast_id: Int,
  landed landed: List(ControlLanded),
) -> #(State, List(Effect)) {
  list.fold(landed, #(state, []), fn(so_far, one) {
    let #(state, effects) = so_far
    let #(held, control) =
      held_controls.add(
        held: state.held,
        state: one.tell.row.state,
        cast_id:,
        instance_id: one.tell.instance_id,
        caster: Nil,
        ends_at_ms: one.ends_at_ms,
      )
    let timer = case one.ends_at_ms {
      lasts.EndsAtMs(ms:) -> [
        StartTimer(timer: timer_of(number: control.number), ends_at_ms: ms),
      ]
      lasts.EndsUntilRemoved -> []
    }
    #(
      State(held:),
      list.append(effects, [
        OwnHeld(state: control.state, instance_id: control.instance_id),
        ToViewers(news: unit_news.CrowdControlApplied(
          state: control.state,
          instance_id: control.instance_id,
        )),
        ..timer
      ]),
    )
  })
}

/// The creature closed its round without a go that names the instance ids `instance_ids`
/// (the deadline passed before the player's answer, or the creature left, broke its charge
/// or died): each control of those ids ends now, in the order held. An id no control has is
/// ignored. The instance ids name the controls; the round's key is not read.
pub fn unlisted(
  state state: State,
  instance_ids instance_ids: List(Int),
) -> #(State, List(Effect)) {
  let #(held, ended) =
    held_controls.end_instances(held: state.held, instance_ids:)
  #(State(held:), list.flat_map(ended, ended_effects(_, cancelling: True)))
}

/// The timer of a control fired: that control ends, as `unlisted` ends one but with no timer to cancel. A timer whose
/// control is gone does nothing.
pub fn fired(
  state state: State,
  timer timer: TimerId,
) -> #(State, List(Effect)) {
  let #(held, ended) =
    held_controls.end_where(held: state.held, when: fn(control) {
      held_controls.has_timer(control)
      && timer_of(number: control.number) == timer
    })
  #(State(held:), list.flat_map(ended, ended_effects(_, cancelling: False)))
}

/// The effects of one control ending: its timer cancelled when it `cancelling` and has one (a
/// timer that fired is spent), its 0x880 and its viewers' news.
fn ended_effects(
  control: held_controls.Control(Nil),
  cancelling cancelling: Bool,
) -> List(Effect) {
  let cancel = case cancelling && held_controls.has_timer(control) {
    True -> [CancelTimer(timer: timer_of(number: control.number))]
    False -> []
  }
  list.append(cancel, [
    OwnEnded(
      state: control.state,
      cast_id: control.cast_id,
      instance_id: control.instance_id,
    ),
    ToViewers(news: unit_news.CrowdControlEnded(
      state: control.state,
      cast_id: control.cast_id,
      instance_id: control.instance_id,
    )),
  ])
}

/// The player died: every control is dropped and its timer cancelled, with no 0x880 (the
/// client clears the states of a dead unit).
pub fn died(state state: State) -> #(State, List(Effect)) {
  let #(held, dropped) = held_controls.drop_all(held: state.held)
  #(
    State(held:),
    dropped
      |> list.filter(held_controls.has_timer)
      |> list.map(fn(control) {
        CancelTimer(timer: timer_of(number: control.number))
      }),
  )
}

/// The timers to cancel as the stay ends: the timer of each control held.
pub fn left(state state: State) -> List(TimerId) {
  held_controls.controls(state.held)
  |> list.filter(held_controls.has_timer)
  |> list.map(fn(control) { timer_of(number: control.number) })
}

/// What a player's held crowd-control states do not do that the client's rows ask for.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Player crowd control",
      missing: "the breakout window of a held state (0xC4): the server sends none, so the client shows no breakout and a stun lasts its full time; the breakout rule is not in the client",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "the slow of a held Snare: the state is held and shown, and the player's speed is not changed",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "the states of a strike the player deflected: none lands, matching the creature side; question: whether a deflected strike's state lands, which no client rule or retail record settles",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "the length scaled by the resilience rating: the branch compares the raw rating with 25 as the decompile reads, so a higher rating can lengthen a state above level 1; question: whether the client compares the rating times a factor with 25",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "the line and floater other players see when a player's Interrupt Armor blocks a state: only the struck player is told, and the others see the armor's count",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "the combat log line of a state that lands on a player: none is sent",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "a forced move stopped by a player's Interrupt Armor: the armor's rule does not see the move, since its rows are not carried to players",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "a player's cast interrupted by a state that lands on the player: the cast goes on",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "dataBits01 of an Interrupt Armor row (type 52) on a player: it is read and not used",
    ),
    gap.Entry(
      area: "Player crowd control",
      missing: "a knocked-away weapon picked up to end a Subdue early: the client's GameFormula 608 names a \"Disarmed Weapon\" creature (60075), the server stands none and the Subdue lasts its full time; question: how the weapon is picked up",
    ),
  ]
}
