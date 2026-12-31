//// What the unit holds of the character's values it reads, each kind with the revision it was
//// applied at. A pure rule: a copy in, the new copies and
//// what the unit writes out.
////
//// ```
//// Copy(revision, change, before)
////     revision above the held one of its kind ─▶ Applied(copies', change, corrections)
////     revision at or below it                 ─▶ Stale(held)     a bug: the caller crashes
//// ```
////
//// - **The unit holds the bars, the quests, the items, the gear and the path as values and the level
////   as its stat 10**: `Copies` holds the revision of each of the six. A level the unit applies is written by
////   the caller into the unit's own record (stat 10, `state.level_of` reads it); `take` only
////   decides whether.
//// - **A stale copy is a bug, and the caller crashes on `Stale`** (genesis_prime/unit/player/copy).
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
//// - **The true frame:** for each item an unconfirmed spend named, the result of a copy (its items
////   with the spends applied again) is a `Correction` when it differs from the copy's own item,
////   which the copy's `before` frames told the client, or, when the copy answered a spend of it
////   (its `before` is empty), from what the unit held before; the caller writes the frames
////   after the copy's own (`item_charge.trued`). An item that ran out meets no second 0x148.

import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/worn_gear.{type Gear}
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/unit/copy.{
  type Bars, type Change, type Quests, type Revisions, AchievementsChanged,
  BarsChanged, BodyChanged, GearChanged, GroupChanged, GuildChanged,
  ItemsChanged, LevelChanged, PathChanged, PvpFlagChanged, QuestsChanged,
  Revisions, TitleChanged, TradeskillsChanged,
}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// What the unit holds of the character's values.
pub type Copies {
  Copies(
    bars: Bars,
    quests: Quests,
    items: List(HeldItem),
    /// The recipes the character holds (TradeskillSchematic2 ids), as its last items copy said.
    schematics: Set(Int),
    /// The GenericUnlockEntry ids the account holds, as its last items copy said: what a
    /// prerequisite of type 245 reads.
    generic_unlocks: Set(Int),
    /// The Item2 ids of the looks the account has unlocked, as its last items copy said: what a
    /// prerequisite of type 275 reads.
    looks: Set(Int),
    /// The mounts the character holds, as its last items copy said.
    collected: List(ability_book.Collected),
    /// The guids offered in the open trade, as its last items copy said.
    offered: Set(Int),
    gear: Gear,
    /// The player's path (0 to 3) as the character's last path copy said, or as it was loaded.
    path: Int,
    /// The tier of each active tradeskill by tradeskill id, as the character's last tradeskills
    /// copy said, or as it was loaded.
    tradeskill_tiers: Dict(Int, Int),
    /// The achievement entries the client holds, by Achievement id, as the unit started with
    /// them and the character's achievement copies changed them since.
    achievements: Dict(Int, AchievementEntry),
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

/// The copies of a unit made with the character's `bars`, `quests`, `items`, `gear` and `path`
/// at `revisions`.
pub fn entering(
  bars bars: Bars,
  quests quests: Quests,
  items items: List(HeldItem),
  schematics schematics: Set(Int),
  generic_unlocks generic_unlocks: Set(Int),
  looks looks: Set(Int),
  collected collected: List(ability_book.Collected),
  gear gear: Gear,
  path path: Int,
  tradeskill_tiers tradeskill_tiers: Dict(Int, Int),
  achievements achievements: Dict(Int, AchievementEntry),
  answered answered: Int,
  revisions revisions: Revisions,
) -> Copies {
  Copies(
    bars:,
    quests:,
    items:,
    schematics:,
    generic_unlocks:,
    looks:,
    collected:,
    offered: set.new(),
    gear:,
    path:,
    tradeskill_tiers:,
    achievements:,
    revisions:,
    unconfirmed: [],
    answered:,
  )
}

/// The held items a use may take: those not offered in the open trade.
pub fn usable(copies copies: Copies) -> List(HeldItem) {
  item_lookup.without(items: copies.items, guids: copies.offered)
}

/// One use of `item` predicted, numbered by a `ref` above every unconfirmed one and the last
/// answered: the item lowered in the unit's items (`item_charge.spend` against the row's
/// `stack_limit` and `max_charges`), the spend kept in `unconfirmed`, and the frame of it.
/// `None` when the use takes nothing (`NothingToSpend`): nothing crosses.
pub fn predicted(
  copies copies: Copies,
  item item: HeldItem,
  stack_limit stack_limit: Option(Int),
  max_charges max_charges: Int,
) -> Option(Predicted) {
  let spend = item_charge.spend(item:, stack_limit:, max_charges:)
  case item_charge.spent(items: copies.items, item:, spend:) {
    #(_, None) -> None
    #(items, Some(frame)) -> {
      let ref =
        list.fold(copies.unconfirmed, copies.answered, fn(top, held) {
          int.max(top, held.ref)
        })
        + 1
      let unconfirmed =
        list.append(copies.unconfirmed, [
          Unconfirmed(
            ref:,
            item_guid: item.item_guid,
            stack_limit:,
            max_charges:,
          ),
        ])
      Some(Predicted(
        copies: Copies(..copies, items:, unconfirmed:),
        ref:,
        frame:,
      ))
    }
  }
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
      case change {
        BarsChanged(bars:) ->
          applied(copies: Copies(..copies, bars:, revisions:), change:)
        LevelChanged(gear:, gear_revision:, ..) ->
          applied(
            copies: Copies(
              ..copies,
              gear:,
              revisions: Revisions(..revisions, gear: gear_revision),
            ),
            change:,
          )
        ItemsChanged(
          items:,
          answered:,
          schematics:,
          generic_unlocks:,
          looks:,
          collected:,
          offered:,
        ) ->
          items_taken(
            copies: Copies(
              ..copies,
              schematics:,
              generic_unlocks:,
              looks:,
              collected:,
              offered:,
              revisions:,
            ),
            items:,
            answered:,
          )
        GearChanged(gear:) ->
          applied(copies: Copies(..copies, gear:, revisions:), change:)
        QuestsChanged(quests:) ->
          applied(copies: Copies(..copies, quests:, revisions:), change:)
        PathChanged(path:) ->
          applied(copies: Copies(..copies, path:, revisions:), change:)
        AchievementsChanged(entries:) ->
          applied(
            copies: Copies(
              ..copies,
              achievements: list.fold(
                entries,
                copies.achievements,
                fn(held, entry) {
                  dict.insert(held, entry.achievement_id, entry)
                },
              ),
              revisions:,
            ),
            change:,
          )
        TitleChanged(..)
        | BodyChanged(..)
        | GuildChanged(..)
        | GroupChanged(..)
        | PvpFlagChanged(..) ->
          applied(copies: Copies(..copies, revisions:), change:)
        TradeskillsChanged(tiers:) ->
          applied(
            copies: Copies(..copies, tradeskill_tiers: tiers, revisions:),
            change:,
          )
      }
    }
  }
}

fn applied(copies copies: Copies, change change: Change) -> Taken {
  Applied(copies:, change:, corrections: [])
}

/// An items copy applied: the copy's items with each unconfirmed spend above `answered`
/// applied again on top (`item_charge.spend` on the item then held, as the press did), the
/// answered ones dropped. For each item an unconfirmed spend named, a `Correction` when the
/// result is not what the client was told: it differs from the copy's own item (the copy's
/// `before` frames told the client that one), or, when the copy answered a spend of it (its
/// `before` is empty), from what the unit held before.
fn items_taken(
  copies before: Copies,
  items items: List(HeldItem),
  answered answered: Int,
) -> Taken {
  let remaining =
    list.filter(before.unconfirmed, fn(spend) { spend.ref > answered })
  let final =
    list.fold(remaining, items, fn(items, spend) {
      case item_lookup.held_with_guid(items:, guid: spend.item_guid) {
        None -> items
        Some(item) ->
          item_charge.spent(
            items:,
            item:,
            spend: item_charge.spend(
              item:,
              stack_limit: spend.stack_limit,
              max_charges: spend.max_charges,
            ),
          ).0
      }
    })
  let corrections =
    list.unique(list.map(before.unconfirmed, fn(spend) { spend.item_guid }))
    |> list.filter_map(fn(guid) {
      let was_answered =
        list.any(before.unconfirmed, fn(spend) {
          spend.item_guid == guid && spend.ref <= answered
        })
      let told = item_lookup.held_with_guid(items: before.items, guid:)
      let now = item_lookup.held_with_guid(items: final, guid:)
      case
        now != item_lookup.held_with_guid(items:, guid:)
        || { was_answered && now != told }
      {
        True -> Ok(Correction(predicted: told, held: now))
        False -> Error(Nil)
      }
    })
  let copies = Copies(..before, items: final, unconfirmed: remaining, answered:)
  Applied(
    copies:,
    change: ItemsChanged(
      items:,
      answered:,
      schematics: copies.schematics,
      generic_unlocks: copies.generic_unlocks,
      looks: copies.looks,
      collected: copies.collected,
      offered: copies.offered,
    ),
    corrections:,
  )
}
