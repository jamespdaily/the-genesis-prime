//// The crowd-control states one unit holds from other units' strikes, as a list of controls:
//// the one shape under a creature's states (genesis_prime/unit/creature/creature_control) and
//// a player's (genesis_prime/unit/life/player_control). Each side keeps its own effects (a
//// creature's timer is a number its rule makes an id of, a player's a `TimerId`; one tells
//// viewers, the other also its own client) and its own rule for whether a state lands; this
//// module keeps only what is the same on both: adding a control with a number, ending one by
//// number, by instance id or by a test, dropping all of them, and which controls have a timer.
////
//// - **A control's number** counts up from 1 for the unit's life and is never used twice;
////   the side's timer is made from it.
//// - **When a control ends** is a `lasts.Ends`: a time in milliseconds, or none (the cast's
////   node ends it). Only a control that ends at a time has a timer (`has_timer`).
//// - **`caster`** is what the side needs to find a control by its caster: a creature's
////   state names the caster's address, a player's names nothing (`Nil`).
//// - **The order** of every list returned is the order the controls were added.

import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/shared/spell/lasts
import gleam/list

/// One state a unit holds: the state, the cast it came from (the strike's cast id, which its
/// 0x880 names), the instance id the caster's go gave it, the caster, when it ends, and its
/// number for the unit's life, which its timer is made from.
pub type Control(caster) {
  Control(
    number: Int,
    state: CrowdControlState,
    cast_id: Int,
    instance_id: Int,
    caster: caster,
    ends_at_ms: lasts.Ends,
  )
}

/// The controls a unit holds and the number of its next one.
pub opaque type Held(caster) {
  Held(controls: List(Control(caster)), next_number: Int)
}

/// A unit that holds no control.
pub fn new() -> Held(caster) {
  Held(controls: [], next_number: 1)
}

/// The controls held, in the order added.
pub fn controls(held held: Held(caster)) -> List(Control(caster)) {
  held.controls
}

/// The states held, one for each control.
pub fn states(held held: Held(caster)) -> List(CrowdControlState) {
  list.map(held.controls, fn(control) { control.state })
}

/// A new control joins the end of the list, with the next number.
pub fn add(
  held held: Held(caster),
  state state: CrowdControlState,
  cast_id cast_id: Int,
  instance_id instance_id: Int,
  caster caster: caster,
  ends_at_ms ends_at_ms: lasts.Ends,
) -> #(Held(caster), Control(caster)) {
  let control =
    Control(
      number: held.next_number,
      state:,
      cast_id:,
      instance_id:,
      caster:,
      ends_at_ms:,
    )
  #(
    Held(
      controls: list.append(held.controls, [control]),
      next_number: held.next_number + 1,
    ),
    control,
  )
}

/// The control of this number leaves the list; a number that names none is an error.
pub fn end_number(
  held held: Held(caster),
  number number: Int,
) -> Result(#(Held(caster), Control(caster)), Nil) {
  case list.find(held.controls, fn(control) { control.number == number }) {
    Error(Nil) -> Error(Nil)
    Ok(control) ->
      Ok(#(
        Held(
          ..held,
          controls: list.filter(held.controls, fn(kept) {
            kept.number != number
          }),
        ),
        control,
      ))
  }
}

/// Each control of one of these instance ids leaves the list, in the order held; an id no
/// control has is ignored.
pub fn end_instances(
  held held: Held(caster),
  instance_ids instance_ids: List(Int),
) -> #(Held(caster), List(Control(caster))) {
  end_where(held:, when: fn(control) {
    list.contains(instance_ids, control.instance_id)
  })
}

/// Each control `when` is true of leaves the list, in the order held.
pub fn end_where(
  held held: Held(caster),
  when when: fn(Control(caster)) -> Bool,
) -> #(Held(caster), List(Control(caster))) {
  let #(ended, kept) = list.partition(held.controls, when)
  #(Held(..held, controls: kept), ended)
}

/// Every control leaves the list, in the order held; the numbers go on from where they were.
pub fn drop_all(
  held held: Held(caster),
) -> #(Held(caster), List(Control(caster))) {
  end_where(held:, when: fn(_) { True })
}

/// Whether the control has a timer: it ends at a time, not with its cast's node.
pub fn has_timer(control control: Control(caster)) -> Bool {
  case control.ends_at_ms {
    lasts.EndsAtMs(..) -> True
    lasts.EndsUntilRemoved -> False
  }
}
