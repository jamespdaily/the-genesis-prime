//// What the unit sends the host and what the unit process is sent, by who takes it (the Design
//// of #1483, 4.2 and 4.2a): each message names the unit that sent it, and the host drops one
//// from a unit it is not attached to. Types only (`code_rule/import_rule`, row `MessageModule`).
////
//// ```
//// unit ─ Entered(from, frames) ─▶ link   the burst: the unit is attached, the character's held frames follow
//// unit ─ Wrote(from, frames)   ─▶ link   frames of the unit's own, in the order it made them
//// unit ─ Gone(from)            ─▶ link   the unit has ended: the next `Entered` is another unit's
//// unit ─ Told(message)         ─▶ character (genesis_prime/character/message)
////
//// the unit process, by its `Unit(address)` in the unit registry (genesis_prime/unit/registry):
//// host (link, character) ─ Mail ─▶ unit    a `TellStamped`: the time of the host's input rides along
//// map, a viewer's unit   ─ Mail ─▶ unit    a `TellCall`: the shell reads the clock for it
//// unit ─ Outgoing ─▶ the host, the map's run, a viewer's unit   in the order the unit's step made them
//// ```
//// - **A message to the unit is a `Mail`**: the five kinds a process sends it. Its timers, its
////   two watches' ends and its stop are the shell's inputs, never mail, so a sender cannot
////   forge one (`genesis_prime/unit/message` `Input` is what the unit's taker takes: a mail
////   or one of those).
//// - **A message from the unit is an `Outgoing`**, and the unit's rule gives each of the host's
////   the `Now` of the input it was taking (`stamp`), which the host's shell takes for the input
////   it makes of it.

import genesis_prime/character/message as character_message
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/map/message as map_message
import genesis_prime/shared/move_stamp.{type Move}
import genesis_prime/step.{type Now}
import genesis_prime/unit/exchange.{type StaySent}
import genesis_prime/unit/message.{type CharacterMessage, type LinkMessage}
import genesis_prime/world_map/unit_address.{type UnitAddress}

/// What the link takes from a unit.
pub type LinkMail {
  /// The unit has written its burst and the client holds the player: the link attaches it and
  /// writes `frames` first, then what the character wrote before it.
  Entered(from: UnitAddress, frames: List(Frame))
  /// Frames the attached unit writes.
  Wrote(from: UnitAddress, frames: List(Frame))
  /// The unit has ended: the link holds the character's frames until the next unit enters.
  Gone(from: UnitAddress)
}

/// What another process sends the unit process; the unit's rule takes each as the `Input` of its
/// kind (genesis_prime/unit/process `input_of`).
pub type Mail {
  /// The link's: a client intent the character decides after the unit read the facts.
  LinkSent(message: LinkMessage)
  /// The host's decoding of a client message the unit decides itself.
  ClientIntended(intent: intent_unit.Intent)
  /// The character's, each naming the character: the unit takes it only from the one it is
  /// attached to.
  CharacterSent(message: CharacterMessage)
  /// The map's notices and relays, a viewer's move, another player's tell and a creature's
  /// fight, as `StaySent` names them. A unit that ended drops one.
  StaySent(sent: StaySent)
  /// The map took the unit out after the character's leave (`Left`): it runs the cleanup if it
  /// has not run, sends its last message and stops.
  TakenOut
}

/// What the unit sends: to its link, its character, its map's run or a viewer's unit.
pub type Outgoing {
  /// To the host's link, at `Connection(link)`; `stamp` is the time of the input the unit was
  /// taking.
  ToLink(stamp: Now, mail: LinkMail)
  /// To the host's character, at `Connection(link)`, in the order the unit's step made it
  /// among its writes: the unit's reply to the character, and its last message.
  ToCharacter(stamp: Now, message: character_message.Message)
  /// To the run of the unit's map, at `Map(map, incarnation)`: a tell the map admits by its own
  /// checks (genesis_prime/unit/tell).
  ToMap(message: map_message.Message)
  /// To the unit of a viewer, at `Unit(to)`: a chunk of the unit's move.
  ToUnit(move: Move)
}
