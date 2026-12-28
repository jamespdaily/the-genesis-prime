//// The game connection's timer for the moment a drop's corpse runs out
//// (`genesis_prime/character/loot_holder`, `genesis_prime/connection/world`): one timer, set for
//// the earliest corpse, and on its firing the drops whose corpse has ended are removed. Expected
//// values come from these places.
//// - `loot_holder.due` and the client's removals: 0x08A1 removes the loot by its owner unit id
////   (0x1405ff100) and 0x0355 removes the pickup unit by its id (0x14007c340).
//// - The clock: the tests' connection enters at monotonic 1000 ms; each step is `after_ms` after
////   that (`item_expiry_support.clock`). The corpse of a kill lies
////   `character_rule_driver_support.corpse_for_ms`, so it ends at 1000 plus that.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/loot_remove
import genesis_prime/data/message/unit_destroyed
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionStep, CancelTimer, OwnEffect, OwnEvent, StartTimer, Woken,
}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import shared/item/item_expiry_support
import support/character_rule_driver_support as driver
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import tools/owned_test

/// The creature the kill is of, whose list is planted: Creature2 73464 with the stimpack.
const beast = 73_464

/// The item the list gives: Item2 14838.
const stimpack = 14_838

/// The connection in the world with the list of the beast planted.
fn entered() -> game_connection.State {
  let settings =
    connection_state.Settings(
      ..support.settings(),
      drops: loot.lists_for(creature: beast, items: [#(stimpack, 3)]),
    )
  support.entered_with_quests_in(settings:, quests: []).0
}

/// A message the player's own unit sends its character, `after_ms` after the entry.
fn sent(
  state state: game_connection.State,
  message message: character_message.Message,
  after_ms after_ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  item_expiry_support.at(
    state:,
    after_ms:,
    event: OwnEvent(
      Woken(message: exchange.SentToCharacter(
        stamp: world_entry_support.now(),
        from: support.own_address(),
        message:,
      )),
    ),
  )
}

/// The kill of the beast and the end of its input, which puts its item and its money in the holder: the state
/// after and the two steps' effects.
fn killed(
  state state: game_connection.State,
  after_ms after_ms: Int,
) -> #(game_connection.State, List(step.Effect(step.ConnectionEffect(Request)))) {
  let #(state, kill) =
    sent(
      state:,
      message: driver.a_kill_of(creature: beast, from: support.own_address()),
      after_ms:,
    )
  let #(state, end) = sent(state:, message: loot.end_of_input(), after_ms:)
  #(
    state,
    list.append(rule_support.effects_of(kill), rule_support.effects_of(end)),
  )
}

/// The moves of the loot holder timer in the effects: ("start", the milliseconds) and ("cancel", 0).
fn loot_timer_moves(
  effects effects: List(step.Effect(step.ConnectionEffect(Request))),
) -> List(#(String, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      OwnEffect(StartTimer(timer:, after_ms:))
        if timer == connection_state.loot_holder_timer
      -> Ok(#("start", after_ms))
      OwnEffect(CancelTimer(timer:))
        if timer == connection_state.loot_holder_timer
      -> Ok(#("cancel", 0))
      _ -> Error(Nil)
    }
  })
}

/// The ids of the frames the step wrote that remove loot or a unit, in order.
fn removals(taken taken: ConnectionStep(Request)) -> List(Frame) {
  list.filter(support.written(taken:), fn(frame: Frame) {
    frame.message_id == loot_remove.message_id
    || frame.message_id == unit_destroyed.message_id
  })
}

pub fn the_loot_holder_timer_fired_removes_the_drops_whose_corpse_ended_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) = killed(state: entered(), after_ms: 0)
  assert loot_timer_moves(effects:) == [#("start", driver.corpse_for_ms)]
    as "the kill's drop starts the timer for the moment its corpse ends"
  // Fired before the deadline: nothing is removed and the timer starts again for what is left.
  let #(state, early) =
    item_expiry_support.fired_at(
      state:,
      timer: connection_state.loot_holder_timer,
      after_ms: driver.corpse_for_ms - 1000,
    )
  assert removals(taken: early) == []
    as "a firing before the deadline removes nothing"
  assert loot_timer_moves(effects: rule_support.effects_of(early))
    == [#("start", 1000)]
    as "and the timer starts again for the 1000 ms left"
  // Fired at the deadline: the loot remove of the corpse, then the removal of its two pickup
  // units, the item's and the money's.
  let #(_, due) =
    item_expiry_support.fired_at(
      state:,
      timer: connection_state.loot_holder_timer,
      after_ms: driver.corpse_for_ms,
    )
  let assert [remove, removed, money_removed] = removals(taken: due)
    as "the loot remove goes out once, then each pickup unit's removal"
  assert remove.message_id == loot_remove.message_id
    as "the loot remove comes first"
  let assert Ok(remove) = loot_remove.decode(remove.body)
    as "the loot remove decodes"
  assert remove.owner_unit_id == driver.killed_unit_id
    as "it names the unit of the corpse"
  assert removed.message_id == unit_destroyed.message_id
    as "the pickup unit's removal comes second"
  assert money_removed.message_id == unit_destroyed.message_id
    as "and the money's pickup unit is removed after it"
  assert loot_timer_moves(effects: rule_support.effects_of(due)) == []
    as "no drop is left, so the timer does not start again"
}
