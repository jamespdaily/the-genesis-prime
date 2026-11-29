//// What the unit holds of the character's values it reads, each kind with the revision it was
//// applied at (the Design of #1483, 4.3 and 4.5). A pure rule: a copy in, the new copies and
//// what the unit writes out.
////
//// ```
//// Copy(revision, change, before)
////     revision above the held one of its kind ─▶ Applied(copies', change)   the unit writes it
////     revision at or below it                 ─▶ Stale(held)                dropped with a debug line
//// ```
////
//// - **The unit holds the bars as a value and the level as its stat 10**: `Copies` holds the
////   revision of each, and the bars. A level the unit applies is written by the caller into
////   the unit's own record (stat 10, `state.level_of` reads it); `take` only decides whether.
//// - **A stale copy changes nothing and is not answered.** Copies come from one sender in
////   revision order, so a stale one is a copy of a unit that was replaced or a resend: the
////   `Applied` of the newer one already met every wait on it (genesis_prime/game/barrier).
//// - **A unit starts with the character's revisions** (`entering`), so a copy sent to the unit
////   before it is stale for the new one and an `Applied` for it never comes.

import genesis_prime/shared/copy.{type Bars, type Change, type Revisions}

/// What the unit holds of the character's values.
pub type Copies {
  Copies(bars: Bars, revisions: Revisions)
}

/// What the unit made of one copy.
pub type Taken {
  /// Applied: the unit holds `copies` now and writes `change`.
  Applied(copies: Copies, change: Change)
  /// Not applied: the unit already holds `held`, at or above the copy's revision.
  Stale(held: Int)
}

/// The copies of a unit made with the character's `bars` at `revisions`.
pub fn entering(bars bars: Bars, revisions revisions: Revisions) -> Copies {
  Copies(bars:, revisions:)
}

// nolint: unused_exports -- a stub of the shape commit; its tests call it in phase 2
/// One copy taken: applied only above the held revision of its kind.
pub fn take(
  copies _copies: Copies,
  revision _revision: Int,
  change _change: Change,
) -> Taken {
  panic as "part 7a1, phase 2"
}
