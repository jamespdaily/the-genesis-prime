//// The start of a move that takes the player to another map: by a departures terminal
//// (genesis_prime/shared/player/departures), a dungeon's entrance
//// (genesis_prime/unit/movement/portal), a dungeon's exit or teleport pad
//// (genesis_prime/unit/player/objective `used`), a goal of a dungeon that takes the group
//// along (genesis_prime/unit/sight/viewers `group_followed`), a fall below a dungeon's
//// floor (genesis_prime/unit/movement/movement_step) or a teleporter pad of the client's map
//// (genesis_prime/unit/movement/pad). Each keeps the place it leads to and starts
//// the 0 ms timer, which fires after the frames of the use (a cast's 0x7fe and 0x361) are
//// carried out; the player leaves its map and joins the place's, as the Holocrypt's leave and
//// join do
//// (`connection/life.leaving_for`, `connection/world.joining_at`).
////
//// ```
//// timer ─▶ due ─ in the world, alive, departing = Some(place)
////                  ─▶ MapChange(place, health) to the character: world_left; map run: Leave(connection)   (LeavingMap, JoinAt(place, health, None))
////           Left ─▶ the map's watch dropped; the landing's map: Join(.., health)
////           Joined ─▶ 0xad, 0x262, .. 0x61, with no 0x25e and no 0x35f (`InWorldEntry`)
////      └ fired in a wait whose answer returns the player to the world (a purchase, a sale,
////        a save of the place, a claim made again) ─▶ held by the connection and taken here
////        once the answer is in (`connection.timer_fired`)
////      └ fired while the player leaves, camps or waits to claim, with a landing kept
////        ─▶ the timer again after `retry_ms`
////      └ otherwise ─▶ nothing
//// ```
////
//// - **The player is kept as it is**: `JoinAt` carries the player's saved health
////   (`player_life.saved_health`), where the Holocrypt's join gives a full one, and the quest
////   log, vendor buyback, items and currencies come with the earlier stay's character
////   (`world_entry.rejoining`).
//// - **A timer that finds no departure does nothing** (the failure table of
////   genesis_prime/shared/player/departures): the player has camped or left the world, is dead, or
////   `departing` was cleared; the timer is dropped with no leave and no join.
//// - **A connection that holds the player but is not standing in the world** (the wait for
////   the account's claim, with the character paused) starts the timer again after `retry_ms`,
////   while a landing is kept; `due` leaves only for a player in the world. A firing that
////   comes while an ask is out waits in the mailbox until the answer (`ask_test`).

import genesis_prime/character/message as character_message
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/player/departures
import genesis_prime/unit/life/player_life

import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import gleam/option.{None, Some}

/// Keeps `to` in `State.departing` and asks for the 0 ms timer that starts the move (`due`).
pub fn begin(
  entered entered: unit_state.State,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  #(unit_state.State(..entered, departing: Some(to)), [
    out.StartTimer(timer: departures.timer, after_ms: 0),
  ])
}

/// The departure timer fired: the leave of the player's map begins when the player is alive
/// with a landing kept in `State.departing`, and the landing is cleared either way.
pub fn due(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  case entered.held_move {
    Some(move) -> sent_again(entered:, move:)
    None -> leaving(entered:)
  }
}

/// The move the character bounced, sent again: a landing only for a player alive now, with the
/// health the player has now, as `leaving` builds it; any other move, the Holocrypt's or a
/// command's, as it was made, with its line and saved health, whether the player is dead or
/// alive.
fn sent_again(
  entered entered: unit_state.State,
  move move: character_message.Move,
) -> #(unit_state.State, List(Out)) {
  let cleared = unit_state.State(..entered, held_move: None)
  case move.kind, player_life.state(life: entered.life) {
    character_message.Landing, player_life.Dead -> #(cleared, [])
    character_message.Landing, player_life.Alive -> #(cleared, [
      out.ToCharacter(message: character_message.MapChange(
        from: cleared.address,
        move: character_message.Move(
          ..move,
          health: Some(player_life.saved_health(life: entered.life)),
        ),
      )),
    ])
    character_message.Ordered, _
    | character_message.ToHome, _
    | character_message.ToVisit(..), _
    -> #(cleared, [
      out.ToCharacter(message: character_message.MapChange(
        from: cleared.address,
        move:,
      )),
    ])
  }
}

/// How long the timer waits before it asks again while the connection leaves, camps or
/// waits to claim.
pub const retry_ms = 100

/// The leave of the tutorial map for a player alive in the world, or nothing for a player that
/// is dead or has no landing kept.
fn leaving(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  let cleared = unit_state.State(..entered, departing: None)
  case entered.departing, player_life.state(life: entered.life) {
    None, _ | _, player_life.Dead -> #(cleared, [])
    Some(place), player_life.Alive -> #(cleared, [
      out.ToCharacter(message: character_message.MapChange(
        from: cleared.address,
        move: character_message.Move(
          place:,
          health: Some(player_life.saved_health(life: entered.life)),
          told: None,
          kind: character_message.Landing,
        ),
      )),
    ])
  }
}
