//// The spend of an item's charge on the game connection (genesis_prime/game/connection): the unit's
//// side of a press of a 0x943 that passed its checks. The rule is genesis_prime/game/item_charge's,
//// which holds the diagram and the failure table; the character's side is
//// genesis_prime/game/character_rule (`Spend`, `Spending`) and the unit's copies are
//// genesis_prime/game/copies (`predicted`, `take`).
////
//// ```
//// InWorld ─ cast.use_item gave Started ─▶ the row's limits, copies.predicted
////     nothing to spend ─▶ cast.item_started at the press, its effects carried out
////     otherwise, in this order:
////       the inventory frame, cast.item_started at the press (adopted with the press id), its
////       effects, then Spend(unit, ref, guid, facts) taken by the character, which asks the
////       store (the connection waits on it, other inputs held)
//// ```
////
//// - **The press is checked once, at the press, against the unit's own copy of the items**, and
////   the cast is made at the press's time: a healing item pressed before a killing blow acts
////   first, and a press after it is judged with the cast started.
//// - **The inventory frame is written before the cast's frames** (`item_charge`'s header).
//// - **The use's own event goes to the character at the press**, inside `release`, before
////   `Spend`; what waits for the answer is the end-of-input work, because each of its steps
////   passes an `Asking` connection by unchanged: the `Moved` events, the save, the creatures'
////   news and the recheck. For the creatures this is the moment the cast was made on main.
//// - **The objectives the spend opens, and the item expiry timer, are the character's at the
////   store's answer**; this module decides neither.
//// - **The cast's effects are carried out by the caller's `release`** (the connection's
////   casting), which this module cannot import: casting asks this module to start the spend.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection
import genesis_prime/game/cast
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/connection/character as connection_character
import genesis_prime/game/connection/state.{type Session, InWorld, Session} as connection_state
import genesis_prime/game/copies
import genesis_prime/game/inventory
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder}
import genesis_prime/link/exchange.{type Request, Continue}
import genesis_prime/shared/item_property
import genesis_prime/step.{type ConnectionEffect, type Effect, type Now}
import gleam/list
import gleam/option.{None, Some}

/// What carries out the cast rule's effects for the connection, in order
/// (`connection/casting.cast_effects`).
pub type Release =
  fn(Session, Now, List(cast_state.Effect)) ->
    #(Session, List(Effect(ConnectionEffect(Request))))

/// The press of the player's 0x943 that passed its checks, as the unit takes it (the sequence is
/// this module's header): the unit's items lowered (`copies.predicted`), the inventory frame
/// written, the cast made at the press's time (`cast.item_started`), adopted and its effects
/// carried out, and `Spend(unit, ref, item_guid, facts)` told to the character. A use that
/// spends nothing makes the cast and tells nothing. The connection waits for no answer here: the
/// character's ask is its own.
pub fn pressed(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  press press: cast_state.ItemPress,
  start start: cast_state.ActivationStart,
  release release: Release,
) -> exchange.Handled(Session) {
  let tables = session.settings.tables
  let assert Ok(item) =
    inventory.held_at(items: entered.copies.items, place: press.place)
    as "the cast rule started the press on the item held at its place"
  let assert Ok(max_charges) =
    item_property.max_charges(tables:, item2_id: item.item2_id.value)
    as "the use check read the item's row"
  let assert Ok(stack_limit) =
    item_property.stack_limit(tables:, item2_id: item.item2_id.value)
    as "the use check read the item's row"
  let #(cast, effects) = cast.item_started(cast: entered.cast, start:, now:)
  let predicted =
    copies.predicted(copies: entered.copies, item:, stack_limit:, max_charges:)
  let copies = case predicted {
    Some(copies.Predicted(copies:, ..)) -> copies
    None -> entered.copies
  }
  let entered = world_entry.Entered(..entered, cast:, copies:)
  let session = Session(..session, status: InWorld(holder:, entered:))
  let first = case predicted {
    Some(copies.Predicted(frame:, ..)) -> [
      connection_state.to_client(session, frame),
    ]
    None -> []
  }
  let #(session, released) = release(session, now, effects)
  let written = list.append(first, released)
  case predicted, connection_state.entered_of(session.status) {
    Some(copies.Predicted(ref:, ..)), Some(entered) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Spend(
          from: entered.address,
          ref:,
          item_guid: item.item_guid,
          facts: connection_state.facts_of(entered:, now:),
        ),
      )
      |> client_connection.prepended(effects: written)
    Some(_), None ->
      panic as "the player is in the world while its use is pressed"
    None, _ -> Continue(session, written)
  }
}
