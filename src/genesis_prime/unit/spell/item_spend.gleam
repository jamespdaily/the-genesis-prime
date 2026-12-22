//// The spend of an item's charge on the game connection (genesis_prime/connection/connection): the unit's
//// side of a press of a 0x943 that passed its checks. The rule is genesis_prime/shared/item/item_charge's,
//// which holds the diagram and the failure table; the character's side is
//// genesis_prime/character/character_rule (`Spend`, `Spending`) and the unit's copies are
//// genesis_prime/unit/player/copies (`predicted`, `take`).
////
//// ```
//// InWorld ─ cast.use_item gave Started ─▶ the row's limits, copies.predicted
////     nothing to spend ─▶ cast.item_started at the press, its effects carried out, then
////       Learn(unit, recipe) for each recipe the item's spell teaches (nothing is spent, so
////       there is no spend to carry them)
////     otherwise, in this order:
////       the inventory frame, cast.item_started at the press (adopted with the press id), its
////       effects, then Spend(unit, ref, guid, facts, teaches) taken by the character, which asks
////       the store to save the spend and the recipes together (the connection waits on it,
////       other inputs held)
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
//// - **The unit only tells**: `Spend` is a `ToCharacter` out, the last of the press; the host
////   delivers it, and the character's ask is its own.

import genesis_prime/character/message as character_message
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/copies
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list
import gleam/option.{Some}

/// What carries out the cast rule's effects for the unit, in order
/// (`connection/casting.cast_effects`).
pub type Release =
  fn(unit_state.State, List(cast_state.Effect)) ->
    #(unit_state.State, List(Out))

/// The press of the player's 0x943 that passed its checks, as the unit takes it (the sequence is
/// this module's header): the unit's items lowered (`copies.predicted`), the inventory frame
/// written, the cast made at the press's time (`cast.item_started`), adopted and its effects
/// carried out, and `Spend(unit, ref, item_guid, facts)` told to the character. A use that
/// spends nothing but teaches recipes tells the character `Learn` for each instead.
pub fn pressed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: cast_state.ItemPress,
  start start: cast_state.ActivationStart,
  release release: Release,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let assert Ok(item) =
    item_lookup.held_at(items: entered.copies.items, place: press.place)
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
    option.None -> entered.copies
  }
  let entered = unit_state.State(..entered, cast:, copies:)
  let first = case predicted {
    Some(copies.Predicted(frame:, ..)) -> [out.Write(frame:)]
    option.None -> []
  }
  let #(entered, released) = release(entered, effects)
  let written = list.append(first, released)
  case predicted {
    Some(copies.Predicted(ref:, ..)) -> #(
      entered,
      list.append(written, [
        out.ToCharacter(message: character_message.Spend(
          from: entered.address,
          ref:,
          item_guid: item.item_guid,
          facts: unit_state.facts_of(entered:, now:),
          teaches: press.teaches,
          open_sets: press.open_sets,
        )),
      ]),
    )
    option.None -> #(
      entered,
      list.append(
        written,
        list.map(press.teaches, fn(tradeskill_schematic2_id) {
          out.ToCharacter(message: character_message.Learn(
            from: entered.address,
            tradeskill_schematic2_id:,
          ))
        }),
      ),
    )
  }
}
