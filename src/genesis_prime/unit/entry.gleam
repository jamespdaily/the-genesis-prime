//// The unit's entry into a world (the Design of #1483, 4.6 "Entry in time"): the unit starts
//// from the character's `UnitStart` and the map's answer, and `begin` writes the burst the
//// client orders, with the character's block between its first and last frames. The character
//// builds the block and everything it keeps (genesis_prime/game/world_entry `joined`); nothing
//// here reads the session.
////
//// ```
//// map ─ Joined(record, loadout, address, incarnation, clock origin) ─▶ character (`joined`)
//// character ─ UnitStart ─▶ start ─▶ unit in Entering (state whole, nothing written)
//// character ─ Begin(from, block) ─▶ begin ─▶ Write 0xAD, 0x262, 0x19B, the block,
////                                           0x636 (or the ghost's frames), the life's outs,
////                                           0xF1, 0x61, then the writes held while Entering
//// ```
////
//// - **The order** is the client's (0x1403b5ad0, 0x14057a630, 0x1403c74d0; the header of
////   genesis_prime/game/world_entry): 0xAD first, 0x262 before 0x19B, the block after 0x19B,
////   0x636, 0xF1 and 0x61 after the block. The held writes follow 0x61: the client has a player
////   only after the burst.
//// - **A `Begin` is taken once, from the attached character, while `Entering`**; one that
////   comes after a `Leave`, a `Left`, the character's end or an earlier `Begin` is dropped with
////   a debug log and writes nothing. A unit that is left before `Begin` writes no burst.
//// - **The character's other frames of the entry** (the chat burst, the system line, a
////   released barrier's frames) are the character's: the link writes them after the unit's
////   first frames.

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/shared/character_address.{type CharacterAddress}
import genesis_prime/shared/loadout.{type Loadout}
import genesis_prime/step.{type Now}
import genesis_prime/unit/message.{type UnitStart}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/state as unit_state
import genesis_prime/world_map/map_id.{type MapId}
import genesis_prime/world_map/unit_address.{type UnitAddress}

/// What the map's answer to the join gives the unit (`map_message.Joined`, which the host
/// reads): the unit's record with its unit id, the loadout, the address and incarnation the
/// map issued and the map's clock origin. A copy of those fields, not the map's message, so the
/// unit's level does not import the map's.
pub type Placement {
  Placement(
    map: MapId,
    address: UnitAddress,
    incarnation: Int,
    unit: UnitCreatePlayer,
    loadout: Loadout,
    clock_origin_ms: Int,
  )
}

/// Why a unit cannot start; the connection ends and the text is logged as an error.
pub type Fault {
  /// The tables have no Base Health row for the character's level, so the gear's bases and the
  /// maximum health are unknown (`gear.bases`, `gear.describe`).
  NoBaseHealth(text: String)
}

/// The unit, whole and `Entering`: the record the map gave with the worn gear's visuals,
/// bases and properties and the class resource and dash (`player_unit`), the unit's
/// properties, resources and look, and the life it enters with (`player_life.entering`, from
/// the saved health and the gear's maximum), made from `start`, the map's `placement` and the
/// tables, with `unit_state.new`. It replaces the first part of `world_entry.joined`. The build
/// adds the saved health to `UnitStart` and the game numbers and class resources to
/// `UnitRules`: nothing else reads them.
pub fn start(
  start _start: UnitStart,
  placement _placement: Placement,
  rules _rules: UnitRules,
) -> Result(unit_state.State, Fault) {
  panic as "the unit's start is built by world_entry.joined until the entry is split"
}

/// The burst, written by the unit that is `Entering` for `from`, its attached character:
/// 0xAD and the place, 0x262 and 0x19B, `block` as it is, the player's control, the life's
/// outs, 0xF1 and 0x61, then the held writes. The unit is `Entered` after it. Any other
/// stage, or a `from` that is not the attached character, is a debug log and no change.
pub fn begin(
  state _state: unit_state.State,
  from _from: CharacterAddress,
  block _block: List(Frame),
  now _now: Now,
) -> #(unit_state.State, List(Out)) {
  panic as "the burst is written by world_entry.joined until the entry is split"
}

/// An input of the unit while it is `Entering` made `outs`: its writes are held and the rest
/// is carried out at once. In any other stage the outs are as they are.
pub fn holding(
  state _state: unit_state.State,
  outs _outs: List(Out),
) -> #(unit_state.State, List(Out)) {
  panic as "the unit holds no writes until the entry is split"
}

/// The unit is left (`Leave`), the map took it out (`Left`) or its character ended: it is
/// `Ended`, and the writes it held are dropped, since the client was never given the player.
/// A unit already `Entered` is `Ended` as it is.
pub fn ended(state _state: unit_state.State) -> unit_state.State {
  panic as "the unit's end is the host's until the entry is split"
}
