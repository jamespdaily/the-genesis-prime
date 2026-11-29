//// What the unit holds of the character's values it reads, each kind with the revision it was
//// applied at (the Design of #1483, 4.3 and 4.5). A pure rule: a copy in, the new copies and
//// what the unit writes out.
////
//// ```
//// Copy(revision, change, before)
////     revision above the held one of its kind ─▶ Applied(copies', change, corrections)
////     revision at or below it                 ─▶ Stale(held)     a bug: the caller crashes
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
//// - **The unit's own write into its items is the prediction of a spend** (`predicted`, the one
////   exception to "a copy is read-only"): it lowers the item at the press, numbers the spend by a
////   `ref` above every one it holds and the character answered, and keeps it in `unconfirmed`
////   with no change of any revision. A copy, taken above its revision, is applied and then each
////   unconfirmed spend above the copy's `answered` is applied again on top (`item_charge.spend`
////   on the item the copy holds, the same rule as the press), so a copy that crosses a press
////   (an expiry, a reward) never gives the charge back and a refused spend is not applied again.
//// - **The true frame:** when a copy answers an unconfirmed spend, the item it named is compared
////   with the unit's prediction of it, and each difference is a `Correction` that the caller
////   writes after the copy's own frames (`item_charge.trued`). A copy that answers no spend has
////   none: its own frames already tell the client.

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/shared/copy.{
  type Bars, type Change, type Quests, type Revisions, BarsChanged, GearChanged,
  ItemsChanged, LevelChanged, QuestsChanged, Revisions,
}
import genesis_prime/shared/worn_gear.{type Gear}
import genesis_prime/store.{type HeldItem}
import gleam/option.{type Option}

/// What the unit holds of the character's values.
pub type Copies {
  Copies(
    bars: Bars,
    quests: Quests,
    items: List(HeldItem),
    gear: Gear,
    revisions: Revisions,
    unconfirmed: List(Unconfirmed),
    answered: Int,
  )
}

/// A spend the unit predicted and told the character (`Spend`) that no copy has answered yet:
/// its `ref`, the item's guid and the facts of the item's row the press read, so the spend is
/// applied again to whichever item a later copy holds.
pub type Unconfirmed {
  Unconfirmed(
    ref: Int,
    item_guid: Int,
    stack_limit: Option(Int),
    max_charges: Int,
  )
}

/// What a press predicted: the spend to tell the character, and the frame of it (0x17f, 0xca or
/// 0x148) the unit writes before the cast's frames.
pub type Predicted {
  Predicted(copies: Copies, ref: Int, frame: Frame)
}

/// An item whose prediction a copy did not bear out: what the unit held of it and what it holds
/// now, either `None` when the item is gone.
pub type Correction {
  Correction(predicted: Option(HeldItem), held: Option(HeldItem))
}

/// What the unit made of one copy.
pub type Taken {
  /// Applied: the unit holds `copies` now and writes `change`.
  Applied(copies: Copies, change: Change, corrections: List(Correction))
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
  answered answered: Int,
  revisions revisions: Revisions,
) -> Copies {
  Copies(bars:, quests:, items:, gear:, revisions:, unconfirmed: [], answered:)
}

/// One use of `item` predicted, numbered by a `ref` above every unconfirmed one and the last
/// answered: the item lowered in the unit's items (`item_charge.spend` against the row's
/// `stack_limit` and `max_charges`), the spend kept in `unconfirmed`, and the frame of it. `None` when the use takes nothing (`NothingToSpend`): nothing crosses.
pub fn predicted(
  copies _copies: Copies,
  item _item: HeldItem,
  stack_limit _stack_limit: Option(Int),
  max_charges _max_charges: Int,
) -> Option(Predicted) {
  panic as "not built"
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
        ItemsChanged(items:, answered:) ->
          Copies(..copies, items:, answered:, revisions:)
        GearChanged(gear:) -> Copies(..copies, gear:, revisions:)
        QuestsChanged(quests:) -> Copies(..copies, quests:, revisions:)
      }
      case copies.unconfirmed {
        [] -> Applied(copies:, change:, corrections: [])
        [_, ..] -> panic as "not built: a copy over unconfirmed spends"
      }
    }
  }
}
