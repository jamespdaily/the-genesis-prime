//// The unit as the host holds it once the unit is a process of its own (the Design of #1483, 4.2
//// and 4.4): an address and the facts the host was given when it started, never a field of the
//// unit's state. The host asks nothing of the unit; what it used to read it is told by a message.
////
//// ```
//// map ─ Joined(placement) ─▶ host: started(placement, character)        attachment Starting
//// host ─ HostTold(Begin) ─▶ unit ─ Entered(from, frames) ─▶ host: attached(unit, from)
//// unit ─ UnitEnded | MapEnded | UnitFailed ─▶ host: the unit's last message; the handle is dropped
//// ```
////
//// - **What the host read of the unit's state, and what replaces it:**
////   - `map`, `incarnation`, `address`, `character`: fields of the handle, from the map's
////     `Placement` and the character's start (they never change in a stay).
////   - the unit's `stage` (an `Entered` unit takes the link's Entered and a `Stopped` none):
////     `attachment`, set by the unit's `Entered`; the end is the unit's last message.
////   - `facts_of`: `Forwarded(seq, intent, facts)` for a client intent the character decides,
////     and `Probe` answered `Faced(kind, facts)` for the character's own triggers (the item expiry,
////     a quest owed, the dev commands).
////   - `counters`: the move sequence, the report number and the movement kinds logged, carried
////     by the unit's last message (`UnitEnded`, `MapEnded`).
////   - `with_cast` and the creatures' told ledger: the unit's own after leaves (`take.settled`).
////   - `without_landing` (a dev command's move clears the unit's pending departure): the
////     `Leave` the move sends ends the unit's timers (`leave.left`), so nothing replaces it.
////   - the entry's world zone: the start's `place`, which the host built.
//// - **A message from an address that is not the attached unit's is dropped** (`from_the_unit`),
////   for each kind the unit sends the host.
//// - **The first `Entered` attaches**: until it, the character's frames are the link's to hold
////   (genesis_prime/link/message `Entered`).

import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type Effect, type Now, OwnEffect,
}
import genesis_prime/shared/player/character_address.{type CharacterAddress}
import genesis_prime/unit/exchange.{type Request, TellUnit}
import genesis_prime/unit/message.{type HostTold}
import genesis_prime/unit/start.{type Placement}
import gleam/bool

/// What the host holds of the unit of its player's stay.
pub type Unit {
  Unit(
    address: UnitAddress,
    /// The map's id and the incarnation of the run the unit is in, which the host tells the map
    /// by (`Map(map, incarnation)`).
    map: MapId,
    incarnation: Int,
    /// The character the unit is for, which each of the character's messages names.
    character: CharacterAddress,
    attachment: Attachment,
  )
}

/// Whether the unit's first `Entered` has reached the host.
pub type Attachment {
  /// The map answered the join and the host told `Begin`: the unit has not written its burst.
  Starting
  /// The unit's `Entered` reached the host: the link writes the burst, then what the character
  /// held.
  Attached
}

/// The handle of the unit the map started, at the answer: `Starting`.
pub fn started(
  placement placement: Placement,
  character character: CharacterAddress,
) -> Unit {
  Unit(
    address: placement.address,
    map: placement.map,
    incarnation: placement.incarnation,
    character:,
    attachment: Starting,
  )
}

/// The handle after the unit `from` entered: `Attached`, or `Error(Nil)` for a message of
/// another unit, which the host drops. A second `Entered` of the unit leaves it attached.
pub fn attached(unit unit: Unit, from from: UnitAddress) -> Result(Unit, Nil) {
  use <- bool.guard(when: !from_the_unit(unit:, from:), return: Error(Nil))
  Ok(Unit(..unit, attachment: Attached))
}

/// Whether a message of the unit `from` is the host's unit's: the host drops each kind from an
/// address that is not.
pub fn from_the_unit(unit unit: Unit, from from: UnitAddress) -> Bool {
  unit.address == from
}

/// The tell of `told` to the unit, which no answer follows, at the time `now` of the input that
/// made it.
pub fn tells(
  unit unit: Unit,
  told told: HostTold,
  now now: Now,
) -> Effect(ConnectionEffect(Request)) {
  OwnEffect(step.Tell(
    to: step.Unit(address: unit.address),
    request: AskGame(TellUnit(unit: unit.address, told:, stamp: now)),
  ))
}
