//// The end-of-step check of the visibility prerequisites that fail for the
//// connection's player (genesis_prime/shared/quest/visibility): after a step that may have
//// changed the quest log, a cast on the player or its faction, or the items the player
//// holds (a type 13, 14 or 246 condition reads them), the hidden set is
//// worked out again from the cast rule's subject (`cast_tick.subject_of`), and a set
//// that differs from the one the entered player holds (`State.hidden`) is kept
//// there and told to the map once (`TellVisibilityChanged`, the map's
//// `VisibilityChanged`). A step that leaves the set as it was tells nothing. A move
//// is checked as well as the steps that change the log, a cast or the faction: a
//// move can change the zone the player stands in, and a type 26 condition reads the
//// zones. A step that ends the connection (`Done`) is not checked: no map is left to
//// tell.
////
//// ```
//// the unit after a step ─▶ checked ─▶ hidden(world's prerequisites, subject)
////                                     same as State.hidden: the unit as it was
////                                     different: State.hidden kept,
////                                                Tell(map, TellVisibilityChanged(c, hidden))
//// ```

import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/visibility
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/exchange
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/dict
import gleam/option.{None}
import gleam/result

/// The unit with the new hidden set kept and the tell of it to the map, when the set the
/// player's subject gives differs from the one held; the unit as it was, and nothing told,
/// otherwise.
pub fn checked(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(Out)) {
  let prerequisites =
    dict.get(unit_settings.visibility, entered.map.world_id)
    |> result.unwrap([])
  use <- bool.guard(when: prerequisites == [], return: #(entered, []))
  let hidden =
    visibility.hidden(
      prerequisites:,
      subject: prerequisite.Subject(
        ..cast_tick.subject_of(
          cast: entered.cast,
          caster: connection_casting.caster_of(
            tables: unit_settings.tables,
            entered:,
          ),
        ),
        // The client tests type 16 in a cast's gates only, so a visibility gate holds no height.
        height: None,
      ),
    )
  use <- bool.guard(when: hidden == entered.hidden, return: #(entered, []))
  #(unit_state.State(..entered, hidden:), [
    out.TellMap(
      request: connection_exchange.AskGame(exchange.TellVisibilityChanged(
        unit: entered.address,
        hidden:,
      )),
    ),
  ])
}
