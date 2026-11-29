//// The character's side of the barrier (the Design of #1483, 4.3 and part 0 decision 1): what
//// keeps a client intent unsettled until the unit has applied each copy it changed, and what
//// holds the character's own frames while a level is not yet applied. A pure rule over
//// `Barrier`, which `game/character`'s `State` holds.
////
//// ```
//// Forwarded(seq, intent) ─▶ intent_decided(seq, waits, frames)
////     no wait and no Level unapplied ─▶ Release(Settled(seq, frames))        at once
////     else                           ─▶ unsettled until each Wait is Applied, then Settled
//// Level sent ─▶ level_wait = its revision ─▶ every later frame of the character is held
//// Applied(from, kind, revision) ─▶ from is the attached unit, and revision is at least the wait
////     ─▶ the wait is done; the held frames go out oldest first, then the Settled
//// ```
////
//// - **The unit is the one that applied.** An `Applied` from another address is dropped (4.2a).
//// - **An `Applied` at or above a wait's revision ends it**: the unit applies a kind's copies in
////   revision order and never lowers its revision, so a later one says the earlier one was applied.
//// - **A new unit ends every wait.** It is made with the character's revisions, so what was sent to
////   the unit that left is in its start (`reattached`); a late `Applied` of the old unit is dropped
////   by the address, whichever of the two comes first.
//// - **One intent is unsettled at a time**: the link holds the client's next frame until `Settled`.
//// - **Held frames keep their order** and go out before the `Settled` that follows the `Applied`.

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/shared/copy.{type Kind, type Revisions}
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/option.{type Option}

/// What the character holds for the barrier.
pub type Barrier {
  Barrier(
    /// The unit the character is attached to: the only sender of an `Applied` it takes.
    unit: UnitAddress,
    /// The last revision sent of each kind.
    sent: Revisions,
    /// The client intent the link waits on, if any.
    unsettled: Option(Unsettled),
    /// The revision of the last `Level` sent, until the unit applies it.
    level_wait: Option(Int),
    /// The frames the character made since that `Level`, oldest first.
    held: List(Frame),
  )
}

/// A decided client intent that waits for the unit.
pub type Unsettled {
  Unsettled(seq: Int, waiting: List(Wait), frames: List(Frame))
}

/// The unit's application of one kind at a revision, which an intent waits for.
pub type Wait {
  Wait(kind: Kind, revision: Int)
}

/// The link's release of an intent: the `Settled` it writes, and the frames the character
/// had held that go out before it.
pub type Release {
  Release(held: List(Frame), settled: Option(Settled))
}

/// The end of one client intent: its number and the frames after the unit's burst.
pub type Settled {
  Settled(seq: Int, frames: List(Frame))
}

/// The barrier of a character attached to the unit `unit`, made with `revisions`.
pub fn attached(
  unit unit: UnitAddress,
  revisions revisions: Revisions,
) -> Barrier {
  Barrier(
    unit:,
    sent: revisions,
    unsettled: option.None,
    level_wait: option.None,
    held: [],
  )
}

// nolint: unused_exports -- a stub of the shape commit; its tests call it in phase 2
/// The next revision of `kind`, which the copy the character is about to send carries. A
/// `LevelKind` revision also holds the character's frames until the unit applies it.
pub fn sent(barrier _barrier: Barrier, kind _kind: Kind) -> #(Barrier, Int) {
  panic as "part 7a1, phase 2"
}

// nolint: unused_exports -- a stub of the shape commit; its tests call it in phase 2
/// The client intent `seq` is decided: `waits` are the copies it changed and `frames` are the
/// frames it writes after the unit's burst. It settles at once with no wait and no level
/// unapplied; otherwise when the last `Applied` comes.
pub fn intent_decided(
  barrier _barrier: Barrier,
  seq _seq: Int,
  waits _waits: List(Wait),
  frames _frames: List(Frame),
) -> #(Barrier, Release) {
  panic as "part 7a1, phase 2"
}

// nolint: unused_exports -- a stub of the shape commit; its tests call it in phase 2
/// Frames the character writes with no intent behind them: the frames to write now, none
/// while a level is unapplied (they are held until its `Applied`).
pub fn own_frames(
  barrier _barrier: Barrier,
  frames _frames: List(Frame),
) -> #(Barrier, List(Frame)) {
  panic as "part 7a1, phase 2"
}

// nolint: unused_exports -- a stub of the shape commit; its tests call it in phase 2
/// The unit `from` applied `kind` at `revision`.
pub fn applied(
  barrier _barrier: Barrier,
  from _from: UnitAddress,
  kind _kind: Kind,
  revision _revision: Int,
) -> #(Barrier, Release) {
  panic as "part 7a1, phase 2"
}

// nolint: unused_exports -- a stub of the shape commit; its tests call it in phase 2
/// The map attached the unit `unit`, made with `revisions`: every wait on the unit that left
/// is met by the new unit's start.
pub fn reattached(
  barrier _barrier: Barrier,
  unit _unit: UnitAddress,
  revisions _revisions: Revisions,
) -> #(Barrier, Release) {
  panic as "part 7a1, phase 2"
}
