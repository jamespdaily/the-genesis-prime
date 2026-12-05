//// The player's class resource on the game connection
//// (genesis_prime/connection/connection): its rule (genesis_prime/shared/spell/class_resource)
//// is kept in the player's `unit/state.State` beside its life, and this module turns what
//// reaches the connection into the rule's inputs and carries out its effects.
////
//// ```
//// the cast rule's Pay (an accepted press)          ─▶ class_resource.pay
//// the cast rule's Gain (a go's gains)              ─▶ class_resource.gain
//// a timer class_resource.owns                     ─▶ class_resource.timer_fired
//// the player's properties changed (0x93a)          ─▶ class_resource.properties_followed (Focus's pool,
////                                                    shares and cost modifier, the dash and sprint energy's maximum and factor)
//// player_life's effects: 0x88c dead                ─▶ class_resource.died
////                        0x88c alive               ─▶ class_resource.came_back
////                        0x89a, the combat flag    ─▶ class_resource.combat_changed
//// the stay left (camp, Holocrypt)                 ─▶ class_resource.left
//// Changed(slot, value) ─▶ 0x935 to the player's own client only (the server's
//// choice: a viewer's client shows no other unit's class resource or Focus); slot -1
//// is Focus, stat 1
//// a step that moved the class's slot or Focus      ─▶ cast.raised (one ResourceMoved for each, the
////                                                    slot first), left pending for the caller's
////                                                    proc pass
//// StartTimer, CancelTimer ─▶ the unit's own timers, as the cast rule's are
//// ```

import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/shared/spell/class_resource
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import gleam/list

/// The unit with its resources changed by the rule's step `change`, and the outs for what the
/// step decided. A class without Focus holds none before or after, so its Focus move is no change.
fn stepped(
  entered entered: unit_state.State,
  change change: fn(class_resource.Resources) ->
    #(class_resource.Resources, List(class_resource.Effect)),
  fired fired: Bool,
) -> #(unit_state.State, List(Out)) {
  let #(resources, effects) = change(entered.resources)
  let moved = fn(slot) {
    cast_state.ResourceMoved(
      slot:,
      from: class_resource.value(resources: entered.resources, slot:),
      to: class_resource.value(resources:, slot:),
      fired:,
    )
  }
  let facts = [
    moved(class_resource.slot(resources: entered.resources)),
    moved(class_resource.focus_slot),
  ]
  #(
    unit_state.State(
      ..entered,
      resources:,
      cast: cast.raised(cast: entered.cast, facts:),
    ),
    carried(entered:, effects:),
  )
}

/// The rule's effects as the unit's outs: a change as 0x935 of the player's own unit to its own
/// client, and its timers.
fn carried(
  entered entered: unit_state.State,
  effects effects: List(class_resource.Effect),
) -> List(Out) {
  list.map(effects, fn(effect) {
    case effect {
      class_resource.Changed(slot:, value:) ->
        out.Write(connection_frames.resource_frame(
          unit_id: entered.unit_id,
          slot:,
          value:,
        ))
      class_resource.StartTimer(timer:, after_ms:) ->
        out.StartTimer(timer:, after_ms:)
      class_resource.CancelTimer(timer:) -> out.CancelTimer(timer:)
    }
  })
}

/// The costs an accepted press pays (genesis_prime/unit/cast/cast `Pay`). A cast a proc fired is a
/// child, and a child never pays (`cost.pulse_costs` gives a cast with a parent no cost, and a
/// child starts with nothing reserved), so the move raises its event.
pub fn paid(
  entered entered: unit_state.State,
  payments payments: List(class_resource.Payment),
) -> #(unit_state.State, List(Out)) {
  stepped(
    entered:,
    change: class_resource.pay(resources: _, payments:),
    fired: False,
  )
}

/// The gains a go gives (genesis_prime/unit/cast/cast `Gain`); the move raises no event when
/// `fired` (a fired cast's).
pub fn gained(
  entered entered: unit_state.State,
  gains gains: List(class_resource.Gain),
  fired fired: Bool,
) -> #(unit_state.State, List(Out)) {
  stepped(entered:, change: class_resource.gain(resources: _, gains:), fired:)
}

/// The player's properties changed: Focus takes the new pool, shares and cost modifier
/// from the player's properties as they now stand.
pub fn properties_followed(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  stepped(
    entered:,
    change: class_resource.properties_followed(
      resources: _,
      properties: entered.properties,
    ),
    fired: False,
  )
}

/// A timer of the rule fired, as the unit takes it.
pub fn timer_fired(
  entered entered: unit_state.State,
  timer timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  stepped(
    entered:,
    change: class_resource.timer_fired(resources: _, timer:),
    fired: False,
  )
}

/// What the effects of a step of the player's life did to the resource, in the
/// order player_life gave them: the death and the coming back (0x88c) and the
/// combat flag (0x89a) the player's own client is written.
pub fn life_effects(
  entered entered: unit_state.State,
  effects effects: List(player_life.Effect),
) -> #(unit_state.State, List(Out)) {
  list.fold(
    player_life.life_events(effects:),
    #(entered, []),
    fn(so_far, event) {
      let #(entered, written) = so_far
      let #(entered, more) = case event {
        player_life.Died ->
          stepped(
            entered:,
            change: fn(resources) { class_resource.died(resources:) },
            fired: False,
          )
        player_life.CameBack ->
          stepped(
            entered:,
            change: fn(resources) { class_resource.came_back(resources:) },
            fired: False,
          )
        player_life.CombatChanged(in_combat:) ->
          stepped(
            entered:,
            change: class_resource.combat_changed(resources: _, in_combat:),
            fired: False,
          )
      }
      #(entered, list.append(written, more))
    },
  )
}

/// The player leaves its stay in the world: the rule's timers are cancelled.
pub fn left(entered entered: unit_state.State) -> List(Out) {
  carried(
    entered:,
    effects: class_resource.left(resources: entered.resources).1,
  )
}
