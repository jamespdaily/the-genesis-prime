//// What the unit holds of the character's values it reads, each kind with the revision it was
//// applied at (the Design of #1483, 4.3 and 4.5). A pure rule: a copy in, the new copies and
//// what the unit writes out.
////
//// ```
//// Copy(revision, change, before)
////     revision above the held one of its kind ─▶ Applied(copies', change)   the unit writes it
////     revision at or below it                 ─▶ Stale(held)                a bug: the caller crashes
//// ```
////
//// - **The unit holds the bars, the quests, the items and the gear as values and the level as its
////   stat 10**: `Copies` holds the revision of each of the five. A level the unit applies is written by
////   the caller into the unit's own record (stat 10, `state.level_of` reads it); `take` only
////   decides whether.
//// - **A stale copy is a bug, and the caller crashes on `Stale`** (genesis_prime/game/connection/copy).
////   One sender sends a kind in revision order, and a copy for a unit that left goes to its
////   address, which the registry drops, so a live unit is never given one at or below its
////   revision; an unanswered copy would leave the link waiting for its `Settled` for good.
//// - **A unit starts with the character's revisions** (`entering`), so a copy sent to the unit
////   before it is stale for the new one and an `Applied` for it never comes.

import genesis_prime/shared/copy.{
  type Bars, type Change, type Quests, type Revisions, BarsChanged, GearChanged,
  ItemsChanged, LevelChanged, QuestsChanged, Revisions,
}
import genesis_prime/shared/worn_gear.{type Gear}
import genesis_prime/store.{type HeldItem}

/// What the unit holds of the character's values.
pub type Copies {
  Copies(
    bars: Bars,
    quests: Quests,
    items: List(HeldItem),
    gear: Gear,
    revisions: Revisions,
  )
}

/// What the unit made of one copy.
pub type Taken {
  /// Applied: the unit holds `copies` now and writes `change`.
  Applied(copies: Copies, change: Change)
  /// Not applied: the unit already holds `held`, at or above the copy's revision.
  Stale(held: Int)
}

/// The copies of a unit made with the character's `bars`, `quests`, `items` and `gear` at
/// `revisions`.
pub fn entering(
  bars bars: Bars,
  quests quests: Quests,
  items items: List(HeldItem),
  gear gear: Gear,
  revisions revisions: Revisions,
) -> Copies {
  Copies(bars:, quests:, items:, gear:, revisions:)
}

/// One copy taken: applied only above the held revision of its kind.
pub fn take(
  copies copies: Copies,
  revision revision: Int,
  change change: Change,
) -> Taken {
  let kind = copy.kind_of(change)
  let held = copy.revision_of(copies.revisions, kind)
  case revision > held {
    False -> Stale(held:)
    True -> {
      let revisions = copy.with_revision(copies.revisions, kind, revision)
      let copies = case change {
        BarsChanged(bars:) -> Copies(..copies, bars:, revisions:)
        LevelChanged(gear:, gear_revision:, ..) ->
          Copies(
            ..copies,
            gear:,
            revisions: Revisions(..revisions, gear: gear_revision),
          )
        ItemsChanged(items:) -> Copies(..copies, items:, revisions:)
        GearChanged(gear:) -> Copies(..copies, gear:, revisions:)
        QuestsChanged(quests:) -> Copies(..copies, quests:, revisions:)
      }
      Applied(copies:, change:)
    }
  }
}
